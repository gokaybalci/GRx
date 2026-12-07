// App font and pure black. Both are read once at launch: UIKit caches fonts and colors in views,
// so a change needs an Instagram restart anyway.
#import "IGT.h"

static NSString *gFontFamily;
static NSCache<NSString *, UIFont *> *gFontCache;
static __thread BOOL gBuildingFont; // our own fontWithDescriptor: call must not be converted again

// Text families Instagram draws with: the system font (".SF…") and its bundled ones.
static BOOL IGTIsTextFamily(NSString *family) {
    for (NSString *prefix in @[@".", @"Instagram Sans", @"InstagramSans", @"IG Sans", @"IGSans", @"Optimistic", @"Facebook Sans", @"FacebookSans"])
        if ([family hasPrefix:prefix]) return YES;
    return NO;
}

// Same size, weight and italic in the chosen family; nil keeps the original.
static UIFont *IGTConvertFont(UIFont *font) {
    if (!gFontFamily || !font || gBuildingFont || !IGTIsTextFamily(font.familyName)) return nil;
    UIFontDescriptor *src = font.fontDescriptor;
    CGFloat weight = [src.fontAttributes[UIFontDescriptorTraitsAttribute][UIFontWeightTrait] doubleValue];
    NSString *name = font.fontName.lowercaseString;
    if (weight == 0) { // named fonts often carry the weight only in their name
        weight = [name containsString:@"black"] || [name containsString:@"heavy"] ? UIFontWeightHeavy
               : [name containsString:@"semibold"] ? UIFontWeightSemibold
               : [name containsString:@"bold"] ? UIFontWeightBold
               : [name containsString:@"medium"] ? UIFontWeightMedium
               : [name containsString:@"light"] ? UIFontWeightLight : UIFontWeightRegular;
    }
    BOOL italic = (src.symbolicTraits & UIFontDescriptorTraitItalic) != 0;
    NSString *key = [NSString stringWithFormat:@"%g/%g/%d", font.pointSize, weight, italic];
    UIFont *converted = [gFontCache objectForKey:key];
    if (converted) return converted;
    UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: gFontFamily,
        UIFontDescriptorTraitsAttribute: @{ UIFontWeightTrait: @(weight) },
    }];
    if (italic) d = [d fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic] ?: d;
    gBuildingFont = YES;
    converted = [UIFont fontWithDescriptor:d size:font.pointSize];
    gBuildingFont = NO;
    if (![converted.familyName isEqualToString:gFontFamily]) return nil; // family not installed
    [gFontCache setObject:converted forKey:key];
    return converted;
}

#define IGT_CONVERT(expr) ({ UIFont *original = (expr); IGTConvertFont(original) ?: original; })

// Instagram's dark grays (e.g. #121212) that only appear in dark mode.
static BOOL IGTIsDarkModeGray(UIColor *color) {
    UITraitCollection *dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
    UITraitCollection *light = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight];
    UIColor *d = [color resolvedColorWithTraitCollection:dark];
    if ([d isEqual:[color resolvedColorWithTraitCollection:light]]) return NO; // static color: leave it
    CGFloat r, g, b, a;
    if (![d getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return a > 0.99 && r + g + b > 0 && MAX(r, MAX(g, b)) <= 0.11 && fabs(r - g) < 0.02 && fabs(g - b) < 0.02;
}

%group Font
%hook UIFont
+ (UIFont *)systemFontOfSize:(CGFloat)size { return IGT_CONVERT(%orig); }
+ (UIFont *)systemFontOfSize:(CGFloat)size weight:(UIFontWeight)weight { return IGT_CONVERT(%orig); }
+ (UIFont *)boldSystemFontOfSize:(CGFloat)size { return IGT_CONVERT(%orig); }
+ (UIFont *)italicSystemFontOfSize:(CGFloat)size { return IGT_CONVERT(%orig); }
+ (UIFont *)fontWithName:(NSString *)name size:(CGFloat)size { return IGT_CONVERT(%orig); }
+ (UIFont *)fontWithDescriptor:(UIFontDescriptor *)descriptor size:(CGFloat)size { return IGT_CONVERT(%orig); }
+ (UIFont *)preferredFontForTextStyle:(UIFontTextStyle)style { return IGT_CONVERT(%orig); }
%end
%end

%group TrueBlack
%hook UIView
- (void)setBackgroundColor:(UIColor *)color {
    if (color && IGTIsDarkModeGray(color)) {
        UIColor *original = color;
        color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.blackColor
                                                                     : [original resolvedColorWithTraitCollection:tc];
        }];
    }
    %orig(color);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    IGTRegisterDownloadedFonts(); // Google Fonts must be registered before the family lookup can find them
    NSString *family = IGTString(@"appFont");
    if (family.length) {
        gFontFamily = [family copy];
        gFontCache = [NSCache new];
        Class meta = object_getClass(UIFont.class);
        BOOL ok = YES;
        for (NSString *sel in @[@"systemFontOfSize:", @"systemFontOfSize:weight:", @"boldSystemFontOfSize:", @"italicSystemFontOfSize:",
                                @"fontWithName:size:", @"fontWithDescriptor:size:", @"preferredFontForTextStyle:"])
            ok = IGTCanHook(meta, NSSelectorFromString(sel), @"app font") && ok;
        if (ok) %init(Font);
    }
    if (IGTFlag(@"trueBlack") && IGTCanHook(UIView.class, @selector(setBackgroundColor:), @"pure black"))
        %init(TrueBlack);
}
