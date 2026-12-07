// App font and pure black. Both are read once at launch: UIKit caches fonts and colors in views,
// so a change needs an Instagram restart anyway.
#import "IGT.h"

static NSString *gFontFamily;
static NSCache<NSString *, UIFont *> *gFontCache;

// The chosen family at this size and weight, or nil to fall back to the system font.
static UIFont *IGTFont(CGFloat size, UIFontWeight weight, BOOL italic) {
    if (!gFontFamily) return nil;
    NSString *cacheKey = [NSString stringWithFormat:@"%g/%g/%d", size, weight, italic];
    UIFont *font = [gFontCache objectForKey:cacheKey];
    if (font) return font;
    UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: gFontFamily,
        UIFontDescriptorTraitsAttribute: @{ UIFontWeightTrait: @(weight) },
    }];
    if (italic) d = [d fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic] ?: d;
    font = [UIFont fontWithDescriptor:d size:size];
    if (![font.familyName isEqualToString:gFontFamily]) return nil; // family not installed
    [gFontCache setObject:font forKey:cacheKey];
    return font;
}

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
+ (UIFont *)systemFontOfSize:(CGFloat)size { return IGTFont(size, UIFontWeightRegular, NO) ?: %orig; }
+ (UIFont *)systemFontOfSize:(CGFloat)size weight:(UIFontWeight)weight { return IGTFont(size, weight, NO) ?: %orig; }
+ (UIFont *)boldSystemFontOfSize:(CGFloat)size { return IGTFont(size, UIFontWeightBold, NO) ?: %orig; }
+ (UIFont *)italicSystemFontOfSize:(CGFloat)size { return IGTFont(size, UIFontWeightRegular, YES) ?: %orig; }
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
    NSString *family = IGTString(@"appFont");
    if (family.length) {
        gFontFamily = [family copy];
        gFontCache = [NSCache new];
        Class meta = object_getClass(UIFont.class);
        if (IGTCanHook(meta, @selector(systemFontOfSize:), @"app font")
            && IGTCanHook(meta, @selector(systemFontOfSize:weight:), @"app font")
            && IGTCanHook(meta, @selector(boldSystemFontOfSize:), @"app font")
            && IGTCanHook(meta, @selector(italicSystemFontOfSize:), @"app font")) %init(Font);
    }
    if (IGTFlag(@"trueBlack") && IGTCanHook(UIView.class, @selector(setBackgroundColor:), @"pure black"))
        %init(TrueBlack);
}
