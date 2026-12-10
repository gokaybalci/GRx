// App font and size, pure black and keyboard. The font and size are read once at launch: UIKit caches fonts in views, so a change
// needs an Instagram restart. Pure black and keyboard follow the setting live (themes and Day & Night switch them).
#import "IGT.h"

static NSString *gFontFamily;
static CGFloat gFontScale = 1;                  // Font Size setting
static NSCache<NSString *, UIFont *> *gFontCache;
// Sizes we made. A variant of a scaled font (bold, same size) keeps its size instead of being scaled twice.
static NSCache<NSString *, NSNumber *> *gScaled;
static __thread BOOL gBuildingFont;
static BOOL gTrueBlack;
static UIColor *gThemeBg, *gThemeAccent; // Theme Colors Everywhere: the chat theme's colors, nil while off
static BOOL gThemeLight;                  // the theme's background is light
static UIKeyboardAppearance gKeyboard; // 0 = Instagram's own
BOOL gIGTKeyboardHooked; // our own fontWithDescriptor: call must not be converted again

// Text families Instagram draws with: the system font (".SF…") and its bundled ones.
static BOOL IGTIsTextFamily(NSString *family) {
    for (NSString *prefix in @[@".", @"Instagram Sans", @"InstagramSans", @"IG Sans", @"IGSans", @"Optimistic", @"Facebook Sans", @"FacebookSans"])
        if ([family hasPrefix:prefix]) return YES;
    return NO;
}

// Same size, weight and italic in the chosen family; nil keeps the original.
static UIFont *IGTConvertFont(UIFont *font) {
    if (!font || gBuildingFont || !IGTIsTextFamily(font.familyName)) return nil;
    if (gFontScale != 1) {
        if (![gScaled objectForKey:[NSString stringWithFormat:@"%g", font.pointSize]]) {
            gBuildingFont = YES;
            font = [font fontWithSize:round(font.pointSize * gFontScale * 100) / 100];
            gBuildingFont = NO;
            [gScaled setObject:@YES forKey:[NSString stringWithFormat:@"%g", font.pointSize]];
            if (!gFontFamily) return font;
        }
    }
    if (!gFontFamily) return nil;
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


static UIColor *IGTMix(UIColor *a, UIColor *b, CGFloat t) {
    CGFloat ar, ag, ab, aa, br, bg, bb, ba;
    [a getRed:&ar green:&ag blue:&ab alpha:&aa];
    [b getRed:&br green:&bg blue:&bb alpha:&ba];
    return [UIColor colorWithRed:ar + (br - ar) * t green:ag + (bg - ag) * t blue:ab + (bb - ab) * t alpha:1];
}

// What the theme turns one resolved background color into: Instagram's base surface becomes the theme's background,
// its raised grays a step off it, and its blue (buttons, links) the theme's accent. nil leaves the color alone.
static UIColor *IGTThemedColor(UIColor *c) {
    CGFloat r, g, b, a;
    if (![c getRed:&r green:&g blue:&b alpha:&a] || a < 0.99) return nil;
    CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b)), lum = 0.299 * r + 0.587 * g + 0.114 * b;
    if (fabs(r - 0) < 0.05 && fabs(g - 0.584) < 0.08 && fabs(b - 0.965) < 0.06) return gThemeAccent;     // #0095F6
    if (fabs(r - 0) < 0.05 && fabs(g - 0.39) < 0.08 && fabs(b - 0.88) < 0.06) return gThemeAccent;       // #0064E0
    if (gThemeLight) {
        if (lo >= 0.97) return gThemeBg;
        if (lo >= 0.9 && hi - lo < 0.06) return IGTMix(gThemeBg, UIColor.blackColor, 0.05);
    } else {
        if (hi <= 0.11) return gThemeBg;
        if (lum < 0.24 && hi - lo < 0.12) return IGTMix(gThemeBg, UIColor.whiteColor, 0.08);
    }
    return nil;
}

static UIColor *IGTThemedBackground(UIColor *color) {
    UITraitCollection *dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
    UITraitCollection *light = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight];
    BOOL dynamic = ![[color resolvedColorWithTraitCollection:dark] isEqual:[color resolvedColorWithTraitCollection:light]];
    if (!dynamic) { // fixed colors are mostly buttons and badges: only Instagram's blue is ours
        UIColor *themed = IGTThemedColor([color resolvedColorWithTraitCollection:light]);
        return themed && themed == gThemeAccent ? themed : color;
    }
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        UIColor *resolved = [color resolvedColorWithTraitCollection:tc];
        if (!gThemeBg || (tc.userInterfaceStyle == UIUserInterfaceStyleDark) == gThemeLight) return resolved; // theme off, or other mode
        return IGTThemedColor(resolved) ?: resolved;
    }];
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
    // Grays set while it's off stay gray until they're set again (or Instagram restarts).
    if (gThemeBg && color) color = IGTThemedBackground(color);
    else if (gTrueBlack && color && IGTIsDarkModeGray(color)) {
        UIColor *original = color;
        color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark && gTrueBlack ? UIColor.blackColor
                                                                     : [original resolvedColorWithTraitCollection:tc];
        }];
    }
    %orig(color);
}
%end
%end

// UIKit doesn't implement the keyboardAppearance getter on UITextField/UITextView themselves (it forwards to the
// input traits), so the appearance is set on the field each time it opens the keyboard instead.
static char kKeyboardSetKey;
static void IGTApplyKeyboard(UIView<UITextInputTraits> *field) {
    if (gKeyboard != UIKeyboardAppearanceDefault) {
        field.keyboardAppearance = gKeyboard;
        objc_setAssociatedObject(field, &kKeyboardSetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (objc_getAssociatedObject(field, &kKeyboardSetKey)) { // back to Instagram's own after we changed it
        field.keyboardAppearance = UIKeyboardAppearanceDefault;
        objc_setAssociatedObject(field, &kKeyboardSetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%group Keyboard
%hook UITextField
- (BOOL)becomeFirstResponder { IGTApplyKeyboard((UIView<UITextInputTraits> *)self); return %orig; }
%end
%hook UITextView
- (BOOL)becomeFirstResponder { IGTApplyKeyboard((UIView<UITextInputTraits> *)self); return %orig; }
%end
%end

static void IGTReadLiveSettings(void) {
    gTrueBlack = IGTFlag(@"trueBlack");
    NSDictionary *chat = IGTFlag(@"themeColors") ? IGTChatThemeColors() : nil;
    gThemeBg = chat[@"background"];
    gThemeAccent = chat[@"accent"];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [gThemeBg getRed:&r green:&g blue:&b alpha:&a];
    gThemeLight = 0.299 * r + 0.587 * g + 0.114 * b >= 0.5;
    NSString *k = IGTString(@"keyboard");
    gKeyboard = [k isEqualToString:@"dark"] ? UIKeyboardAppearanceDark : [k isEqualToString:@"light"] ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDefault;
}

%ctor {
    if (IGTIsExtension()) return;
    IGTRegisterDownloadedFonts(); // Google Fonts must be registered before the family lookup can find them
    NSString *family = IGTString(@"appFont");
    CGFloat scale = IGTString(@"fontSize").doubleValue;
    if (scale >= 0.5 && scale <= 2) gFontScale = scale;
    if (family.length || gFontScale != 1) {
        if (family.length) gFontFamily = [family copy];
        gFontCache = [NSCache new];
        gScaled = [NSCache new];
        Class meta = object_getClass(UIFont.class);
        BOOL ok = YES;
        for (NSString *sel in @[@"systemFontOfSize:", @"systemFontOfSize:weight:", @"boldSystemFontOfSize:", @"italicSystemFontOfSize:",
                                @"fontWithName:size:", @"fontWithDescriptor:size:", @"preferredFontForTextStyle:"])
            ok = IGTCanHook(meta, NSSelectorFromString(sel), @"app font") && ok;
        if (ok) %init(Font);
    }
    IGTReadLiveSettings();
    [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) { IGTReadLiveSettings(); }];
    // Always on (cheap while off) so a theme switching to pure black works without a restart for new views.
    if (IGTCanHook(UIView.class, @selector(setBackgroundColor:), @"pure black")) %init(TrueBlack);
    if (IGTCanHook(UITextField.class, @selector(becomeFirstResponder), @"keyboard")
        && IGTCanHook(UITextView.class, @selector(becomeFirstResponder), @"keyboard")) {
        %init(Keyboard);
        gIGTKeyboardHooked = YES;
    }
}
