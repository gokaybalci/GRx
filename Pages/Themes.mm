// Themes page: a theme is a saved look (background, pure black, keyboard, app icon) you switch between with the
// cards at the top. Each theme carries its own font and chat theme too. The theme in use is always the live settings:
// changing one of its keys saves it into that theme, or into a new copy when the theme is built in.
#import "../IGT.h"
#import "../Logic.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Chat themes

// Chat theme presets: id, label, background, accent, optional background pattern.
static NSArray<NSArray<NSString *> *> *IGTChatThemePresets(void) {
    return @[
        @[@"stars", @"Starry Night", @"#0B1020", @"#7C9CFF", @"stars"],
        @[@"waves", @"Ocean Waves", @"#0E3A4F", @"#4FD1C5", @"waves"],
        @[@"leaves", @"Garden", @"#14261C", @"#7BD389", @"leaves"],
        @[@"doodles", @"Doodles", @"#FAF7F0", @"#8A6D3B", @"doodles"],
        @[@"terminal", @"Terminal", @"#020B04", @"#2BFF70"],
        @[@"black", @"Black", @"#000000", @"#5B3BF5"],
        @[@"midnight", @"Midnight", @"#0B1020", @"#7C9CFF"],
        @[@"ocean", @"Ocean", @"#0E3A4F", @"#4FD1C5"],
        @[@"forest", @"Forest", @"#14261C", @"#7BD389"],
        @[@"sunset", @"Sunset", @"#2B1320", @"#FF8A5B"],
        @[@"rose", @"Rose", @"#FFF1F3", @"#E0497A"],
        @[@"paper", @"Paper", @"#FAF7F0", @"#8A6D3B"],
    ];
}

// Patterns: seamless PNG tiles (tools/make_patterns.py) on the GRx server. Only downloaded when you tap Download.
static NSArray<NSArray<NSString *> *> *IGTChatPatterns(void) {
    return @[@[@"stars", @"Stars"], @[@"waves", @"Waves"], @[@"leaves", @"Leaves"], @[@"doodles", @"Doodles"]];
}

static NSURL *IGTChatPatternFile(NSString *name) {
    NSURL *lib = [NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    return [[lib URLByAppendingPathComponent:@"GRx-Backgrounds"] URLByAppendingPathComponent:[name stringByAppendingString:@".png"]];
}

static NSCache *IGTChatPatternCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    return cache;
}

static UIImage *IGTChatPattern(NSString *name) {
    if (!name.length) return nil;
    NSCache *cache = IGTChatPatternCache();
    UIImage *img = [cache objectForKey:name];
    if (img) return img;
    NSData *data = [NSData dataWithContentsOfURL:IGTChatPatternFile(name)];
    img = data ? [UIImage imageWithData:data scale:3] : nil; // tiles are drawn for @3x
    if (img) [cache setObject:img forKey:name];
    return img;
}

static void IGTDownloadChatPattern(NSString *name, void (^done)(BOOL ok)) {
    NSString *server = [@GRX_ACCOUNT_SERVER stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/backgrounds/%@.png", server, name]];
    if (![server hasPrefix:@"https://"] || !url) { done(NO); return; }
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *tmp, NSURLResponse *r, NSError *err) {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *dest = IGTChatPatternFile(name);
        // An error page is not an image: keep only a 200 that UIKit can read.
        BOOL ok = tmp && [(NSHTTPURLResponse *)r statusCode] == 200 && [UIImage imageWithData:[NSData dataWithContentsOfURL:tmp]];
        if (ok) {
            [fm createDirectoryAtURL:dest.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [fm removeItemAtURL:dest error:nil];
            ok = [fm moveItemAtURL:tmp toURL:dest error:&err];
        }
        if (!ok) IGTLog(@"chat background %@ failed: HTTP %ld %@", name, (long)[(NSHTTPURLResponse *)r statusCode], err.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{ done(ok); });
    }] resume];
}

NSDictionary *IGTChatThemeColors(void) {
    NSString *theme = IGTString(@"chatTheme");
    NSString *bg = nil, *accent = nil, *pattern = nil;
    if ([theme isEqualToString:@"custom"]) {
        bg = IGTString(@"chatThemeBackground");
        accent = IGTString(@"chatThemeAccent");
    }
    for (NSArray *p in IGTChatThemePresets())
        if ([p[0] isEqualToString:theme]) { bg = p[2]; accent = p[3]; pattern = p.count > 4 ? p[4] : nil; }
    UIColor *b = IGTColorFromHex(bg), *a = IGTColorFromHex(accent);
    if (!b || !a) return nil;
    UIImage *tile = IGTChatPattern(pattern); // nil until downloaded: the plain colors show
    return tile ? @{ @"background": b, @"accent": a, @"pattern": tile } : @{ @"background": b, @"accent": a };
}

#pragma mark - Theme store

static BOOL gApplying; // switching themes: our own IGTSet calls aren't edits

static BOOL IGTIsSwitchKey(NSString *k) { return [k isEqualToString:@"trueBlack"] || [k isEqualToString:@"themeColors"]; }

static NSArray<NSString *> *IGTThemeKeys(void) { return @[@"appearance", @"trueBlack", @"themeColors", @"keyboard", @"appIcon", @"appFont", @"fontSize", @"chatTheme", @"chatThemeBackground", @"chatThemeAccent"]; }

static NSArray<NSDictionary *> *IGTBuiltInThemes(void) {
    return @[
        @{ @"id": @"blossom", @"name": @"Blossom", @"builtIn": @YES,
           @"values": @{ @"appearance": @"light", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"light", @"appIcon": @"Blossom", @"appFont": @"", @"chatTheme": @"rose" },
           @"preview": @[@"#FDE6EC", @"#FBD0DC", @"#FFFFFF", @"#F2557C"] }, // card, panel, incoming bubble, accent
        // Fonts ship with iOS; the chat pattern shows once it's downloaded (Chat Themes › Backgrounds).
        @{ @"id": @"starry", @"name": @"Starry Night", @"builtIn": @YES,
           @"values": @{ @"appearance": @"dark", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"dark", @"appIcon": @"Starry", @"appFont": @"Avenir Next", @"chatTheme": @"stars" },
           @"preview": @[@"#0B1020", @"#151B33", @"#1F2747", @"#7C9CFF"] },
        @{ @"id": @"ocean", @"name": @"Ocean", @"builtIn": @YES,
           @"values": @{ @"appearance": @"dark", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"dark", @"appIcon": @"Ocean", @"appFont": @"Futura", @"chatTheme": @"waves" },
           @"preview": @[@"#0E3A4F", @"#12475F", @"#1A5A75", @"#4FD1C5"] },
        @{ @"id": @"garden", @"name": @"Garden", @"builtIn": @YES,
           @"values": @{ @"appearance": @"dark", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"dark", @"appIcon": @"Garden", @"appFont": @"Palatino", @"chatTheme": @"leaves" },
           @"preview": @[@"#14261C", @"#1B3326", @"#244232", @"#7BD389"] },
        @{ @"id": @"doodles", @"name": @"Doodles", @"builtIn": @YES,
           @"values": @{ @"appearance": @"light", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"light", @"appIcon": @"Doodle", @"appFont": @"Chalkboard SE", @"chatTheme": @"doodles" },
           @"preview": @[@"#FAF7F0", @"#F0EADC", @"#FFFFFF", @"#8A6D3B"] },
        // A green phosphor screen: monospaced font, black-green surfaces, bright green accent.
        @{ @"id": @"terminal", @"name": @"Terminal", @"builtIn": @YES,
           @"values": @{ @"appearance": @"dark", @"trueBlack": @NO, @"themeColors": @YES, @"keyboard": @"dark", @"appIcon": @"Terminal", @"appFont": @"Courier New", @"chatTheme": @"terminal" },
           @"preview": @[@"#020B04", @"#06180B", @"#0C2A14", @"#2BFF70"] },
    ];
}

static NSDictionary *IGTLiveValues(void) {
    NSMutableDictionary *v = [NSMutableDictionary dictionary];
    for (NSString *k in IGTThemeKeys()) v[k] = IGTIsSwitchKey(k) ? @(IGTFlag(k)) : IGTString(k);
    return v;
}

static NSArray<NSDictionary *> *IGTUserThemes(void) {
    NSData *json = [IGTString(@"themes") dataUsingEncoding:NSUTF8StringEncoding];
    NSArray *saved = json.length ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    // Saved themes can come back from a GRx account: keep only well-formed ones.
    NSMutableArray *ok = [NSMutableArray array];
    if ([saved isKindOfClass:NSArray.class])
        for (NSDictionary *t in saved)
            if ([t isKindOfClass:NSDictionary.class] && [t[@"id"] isKindOfClass:NSString.class]
                && [t[@"name"] isKindOfClass:NSString.class] && [t[@"values"] isKindOfClass:NSDictionary.class]) [ok addObject:t];
    if (ok.count) return ok;
    // Before any theme is saved, your current look is "My Theme".
    return @[ @{ @"id": @"my", @"name": @"My Theme", @"values": IGTLiveValues() } ];
}

static void IGTSaveThemes(NSArray<NSDictionary *> *themes) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:themes options:0 error:nil];
    if (json) IGTSet(@"themes", [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]);
}

static NSArray<NSDictionary *> *IGTAllThemes(void) { return [IGTBuiltInThemes() arrayByAddingObjectsFromArray:IGTUserThemes()]; }

static NSDictionary *IGTThemeWithId(NSString *id_) {
    for (NSDictionary *t in IGTAllThemes()) if ([t[@"id"] isEqual:id_]) return t;
    return nil;
}

static NSDictionary *IGTCurrentTheme(void) { return IGTThemeWithId(IGTString(@"currentTheme")) ?: IGTUserThemes().firstObject; }
NSString *IGTCurrentThemeName(void) { return IGTCurrentTheme()[@"name"]; }

static void IGTUseTheme(NSDictionary *theme) {
    IGTSaveThemes(IGTUserThemes()); // keeps a not-yet-saved "My Theme" before leaving it
    NSDictionary *live = IGTLiveValues(), *values = theme[@"values"];
    gApplying = YES;
    for (NSString *k in IGTThemeKeys()) {
        id v = values[k] ?: ([k isEqualToString:@"themeColors"] ? @NO : nil); // themes saved before it existed don't recolor the app
        BOOL typed = IGTIsSwitchKey(k) ? [v isKindOfClass:NSNumber.class] : [v isKindOfClass:NSString.class];
        if (typed && ![v isEqual:live[k]]) IGTSet(k, v); // unchanged icon: no iOS alert
    }
    gApplying = NO;
    IGTSet(@"currentTheme", theme[@"id"]);
}

static NSDictionary *IGTAddTheme(NSString *name, NSDictionary *values) {
    NSDictionary *theme = @{ @"id": NSUUID.UUID.UUIDString, @"name": name, @"values": values };
    IGTSaveThemes([IGTUserThemes() arrayByAddingObject:theme]);
    return theme;
}

static void IGTReplaceTheme(NSDictionary *old, NSDictionary *updated) {
    NSMutableArray *themes = [IGTUserThemes() mutableCopy];
    NSUInteger i = [themes indexOfObjectPassingTest:^BOOL(NSDictionary *t, NSUInteger idx, BOOL *stop) { return [t[@"id"] isEqual:old[@"id"]]; }];
    if (i == NSNotFound) return;
    if (updated) themes[i] = updated; else [themes removeObjectAtIndex:i];
    IGTSaveThemes(themes);
}

// An edit to a theme key while a theme is in use.
static void IGTThemeKeyChanged(void) {
    NSDictionary *current = IGTCurrentTheme();
    if ([current[@"builtIn"] boolValue]) {
        NSDictionary *copy = IGTAddTheme([current[@"name"] stringByAppendingString:@" Copy"], IGTLiveValues());
        IGTSet(@"currentTheme", copy[@"id"]);
    } else {
        NSMutableDictionary *t = [current mutableCopy];
        t[@"values"] = IGTLiveValues();
        IGTReplaceTheme(current, t);
    }
}

static void IGTDayNightCheck(void) {
    if (!IGTFlag(@"dayNight")) return;
    NSInteger h = [NSCalendar.currentCalendar component:NSCalendarUnitHour fromDate:NSDate.date];
    NSInteger day = IGTString(@"dayStart").integerValue, night = IGTString(@"nightStart").integerValue;
    BOOL isDay = IGTIsDayHour((int)h, (int)day, (int)night);
    NSDictionary *want = IGTThemeWithId(IGTString(isDay ? @"dayTheme" : @"nightTheme"));
    if (want && ![want[@"id"] isEqual:IGTCurrentTheme()[@"id"]]) IGTUseTheme(want);
}

__attribute__((constructor)) static void IGTThemesInit(void) {
    if (IGTIsExtension()) return;
    [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) {
        if (!gApplying && !gIGTBulkApply && [IGTThemeKeys() containsObject:n.object]) IGTThemeKeyChanged();
        if ([@[@"dayNight", @"dayTheme", @"nightTheme", @"dayStart", @"nightStart"] containsObject:n.object]) IGTDayNightCheck();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) { IGTDayNightCheck(); }];
    [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) { IGTDayNightCheck(); }];
}

#pragma mark - Theme files

static NSDictionary *IGTThemeFromJSON(NSData *data) {
    NSDictionary *file = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![file isKindOfClass:NSDictionary.class] || ![file[@"values"] isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *k in IGTThemeKeys()) { // only known keys, with the right type
        id v = file[@"values"][k];
        if (IGTIsSwitchKey(k) ? [v isKindOfClass:NSNumber.class] : [v isKindOfClass:NSString.class]) values[k] = v;
    }
    NSString *name = [file[@"name"] isKindOfClass:NSString.class] && [file[@"name"] length] ? file[@"name"] : @"Imported Theme";
    return values.count ? @{ @"name": name, @"values": values } : nil;
}

static void IGTShareTheme(NSDictionary *theme, UINavigationController *nav, UIView *from) {
    NSString *file = [[theme[@"name"] stringByReplacingOccurrencesOfString:@"/" withString:@"-"] stringByAppendingString:@".json"];
    NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:file];
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{ @"name": theme[@"name"], @"values": theme[@"values"] }
                                                   options:NSJSONWritingPrettyPrinted error:nil];
    if (![json writeToURL:url atomically:YES]) { IGTToast(@"Couldn't save the theme"); return; }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView = from;
    [nav presentViewController:share animated:YES completion:nil];
}

#pragma mark - Pages

static NSArray<NSDictionary *> *IGTCustomizePage(void);
static NSArray<NSDictionary *> *IGTChatThemesPage(void);
static NSArray<NSDictionary *> *IGTFontsPage(void);

// The page on top reloads in viewWillAppear; call it after changes made from inside the page.
static void IGTRefresh(UINavigationController *nav) { [nav.topViewController viewWillAppear:NO]; }

static void IGTRenameTheme(NSDictionary *theme, UINavigationController *nav) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename Theme" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = theme[@"name"]; f.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    __weak UIAlertController *weak = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!name.length) return;
        NSMutableDictionary *t = [theme mutableCopy];
        t[@"name"] = name;
        IGTReplaceTheme(theme, t);
        IGTRefresh(nav);
    }]];
    [nav presentViewController:a animated:YES completion:nil];
}

static void IGTThemeMenu(NSDictionary *theme, UINavigationController *nav, UIView *from) {
    BOOL builtIn = [theme[@"builtIn"] boolValue], inUse = [theme[@"id"] isEqual:IGTCurrentTheme()[@"id"]];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:theme[@"name"] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.popoverPresentationController.sourceView = from;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Customize" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        if (!inUse) IGTUseTheme(theme);
        [nav pushViewController:IGTPageViewController(@"Customize", ^{ return IGTCustomizePage(); }) animated:YES];
    }]];
    if (!builtIn) [sheet addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        IGTRenameTheme(theme, nav);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Duplicate" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        IGTAddTheme([theme[@"name"] stringByAppendingString:@" Copy"], inUse ? IGTLiveValues() : theme[@"values"]);
        IGTRefresh(nav);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Share" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        IGTShareTheme(theme, nav, from);
    }]];
    if (!builtIn && !inUse) [sheet addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        IGTConfirm([NSString stringWithFormat:@"Delete %@?", theme[@"name"]], @"Delete", ^{ IGTReplaceTheme(theme, nil); IGTRefresh(nav); });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [nav presentViewController:sheet animated:YES completion:nil];
}

static void IGTAddThemeMenu(UINavigationController *nav, UIView *from) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.popoverPresentationController.sourceView = from;
    [sheet addAction:[UIAlertAction actionWithTitle:@"New Theme" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *name = [NSString stringWithFormat:@"Theme %lu", (unsigned long)IGTUserThemes().count + 1];
        IGTUseTheme(IGTAddTheme(name, IGTLiveValues())); // starts as a copy of the look you have now
        [nav pushViewController:IGTPageViewController(@"Customize", ^{ return IGTCustomizePage(); }) animated:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Import Theme File" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        IGTPickFiles(nav, @[UTTypeJSON], NO, ^(NSArray<NSURL *> *urls) {
            NSDictionary *file = IGTThemeFromJSON([NSData dataWithContentsOfURL:urls.firstObject]);
            if (!file) { IGTToast(@"That isn't an GRx theme"); return; }
            IGTUseTheme(IGTAddTheme(file[@"name"], file[@"values"]));
            IGTRefresh(nav);
        });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [nav presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Theme cards

static const CGFloat kCardW = 150, kCardH = 190, kRing = 6;

static void IGTOnGesture(UIView *v, UIGestureRecognizer *g, IGTBlockTarget *target) {
    [g addTarget:target action:@selector(fire:)];
    [v addGestureRecognizer:g];
    NSMutableArray *targets = objc_getAssociatedObject(v, @selector(fire:)) ?: [NSMutableArray array];
    [targets addObject:target];
    objc_setAssociatedObject(v, @selector(fire:), targets, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UILabel *IGTBubble(NSString *text, UIColor *bg, UIColor *fg) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    l.textColor = fg;
    l.backgroundColor = bg;
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 13;
    l.clipsToBounds = YES;
    [l sizeToFit];
    l.bounds = CGRectMake(0, 0, l.bounds.size.width + 20, 26);
    return l;
}

// Card, inner panel, incoming bubble, accent and text colors for a theme's preview.
static NSArray<UIColor *> *IGTPreviewColors(NSDictionary *theme) {
    NSArray *fixed = theme[@"preview"];
    if (fixed) return @[IGTColorFromHex(fixed[0]), IGTColorFromHex(fixed[1]), IGTColorFromHex(fixed[2]), IGTColorFromHex(fixed[3]), UIColor.blackColor];
    NSDictionary *v = theme[@"values"];
    UIColor *accent = IGTChatThemeColors()[@"accent"] ?: IGTColorFromHex(@"#5B3BF5");
    BOOL dark = [v[@"appearance"] isEqual:@"dark"]
        || (![v[@"appearance"] isEqual:@"light"] && UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (!dark) return @[UIColor.whiteColor, IGTColorFromHex(@"#F0F0F4"), UIColor.whiteColor, accent, UIColor.blackColor];
    return @[[v[@"trueBlack"] boolValue] ? UIColor.blackColor : IGTColorFromHex(@"#1C1C1E"), IGTColorFromHex(@"#1C1F24"),
             IGTColorFromHex(@"#2E3238"), accent, UIColor.whiteColor];
}

static UIView *IGTThemeCard(NSDictionary *theme, BOOL selected, UINavigationController *nav) {
    NSArray<UIColor *> *c = IGTPreviewColors(theme);
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kCardW + 2 * kRing, kCardH + 2 * kRing + 52)];
    UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kCardW + 2 * kRing, kCardH + 2 * kRing)];
    ring.layer.cornerRadius = 24 + kRing;
    ring.layer.borderWidth = selected ? 3 : 0;
    ring.layer.borderColor = IGTPalette(IGTPaletteText).CGColor;
    [wrap addSubview:ring];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(kRing, kRing, kCardW, kCardH)];
    card.backgroundColor = c[0];
    card.layer.cornerRadius = 24;
    card.layer.borderWidth = selected ? 0 : 1;
    card.layer.borderColor = [IGTPalette(IGTPaletteText) colorWithAlphaComponent:0.12].CGColor;
    card.clipsToBounds = YES;
    [wrap addSubview:card];

    UILabel *aa = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, 80, 44)];
    aa.text = @"Aa";
    aa.font = [UIFont systemFontOfSize:34 weight:UIFontWeightBold];
    aa.textColor = c[4];
    [card addSubview:aa];
    UIImageView *icon = [[UIImageView alloc] initWithImage:IGTAppIconImage(theme[@"values"][@"appIcon"]) ?: IGTAppIconImage(@"")];
    icon.frame = CGRectMake(kCardW - 42, 14, 28, 28);
    icon.layer.cornerRadius = 7;
    icon.clipsToBounds = YES;
    [card addSubview:icon];

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(14, 56, kCardW - 28, kCardH - 70)];
    panel.backgroundColor = c[1];
    panel.layer.cornerRadius = 14;
    [card addSubview:panel];
    UILabel *hey = IGTBubble(@"Hey! 👋", c[2], c[4]);
    hey.frame = (CGRect){CGPointMake(8, 10), hey.bounds.size};
    [panel addSubview:hey];
    UILabel *love = IGTBubble(@"Love this look", c[3], UIColor.whiteColor);
    love.frame = (CGRect){CGPointMake(MAX(4, panel.bounds.size.width - love.bounds.size.width - 8), 44), love.bounds.size};
    [panel addSubview:love];
    if (selected) {
        UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightBold]]];
        check.tintColor = IGTPalette(IGTPaletteBackground);
        check.backgroundColor = IGTPalette(IGTPaletteText); // fills the check mark itself
        check.layer.cornerRadius = 13;
        check.frame = CGRectMake(panel.bounds.size.width - 32, panel.bounds.size.height - 32, 26, 26);
        check.contentMode = UIViewContentModeCenter;
        [panel addSubview:check];
    }

    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(0, kCardH + 2 * kRing + 6, wrap.bounds.size.width, 22)];
    name.text = theme[@"name"];
    name.textAlignment = NSTextAlignmentCenter;
    name.textColor = IGTPalette(IGTPaletteText);
    name.font = [UIFont systemFontOfSize:17 weight:selected ? UIFontWeightSemibold : UIFontWeightRegular];
    [wrap addSubview:name];
    if ([theme[@"builtIn"] boolValue]) {
        UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(0, CGRectGetMaxY(name.frame), wrap.bounds.size.width, 20)];
        sub.text = @"Built-in";
        sub.textAlignment = NSTextAlignmentCenter;
        sub.textColor = IGTPalette(IGTPaletteDim);
        sub.font = [UIFont systemFontOfSize:14];
        [wrap addSubview:sub];
    }
    wrap.isAccessibilityElement = YES;
    wrap.accessibilityLabel = theme[@"name"];
    wrap.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);

    __weak UIView *weakWrap = wrap;
    IGTBlockTarget *tap = [IGTBlockTarget new];
    tap.block = ^(id g) {
        if (selected) return;
        IGTUseTheme(theme);
        IGTRefresh(nav);
        // Fonts and the colors of screens that are already open are only read when Instagram starts.
        IGTAskRestart([NSString stringWithFormat:@"Close Instagram so %@ applies everywhere? Open it again from the Home Screen.", theme[@"name"]]);
    };
    IGTOnGesture(wrap, [UITapGestureRecognizer new], tap);
    IGTBlockTarget *hold = [IGTBlockTarget new];
    hold.block = ^(UILongPressGestureRecognizer *g) { if (g.state == UIGestureRecognizerStateBegan) IGTThemeMenu(theme, nav, weakWrap); };
    IGTOnGesture(wrap, [UILongPressGestureRecognizer new], hold);
    return wrap;
}

static UIView *IGTAddThemeCard(UINavigationController *nav) {
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kCardW + 2 * kRing, kCardH + 2 * kRing + 52)];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(kRing, kRing, kCardW, kCardH)];
    card.backgroundColor = IGTPalette(IGTPaletteCard);
    card.layer.cornerRadius = 24;
    [wrap addSubview:card];
    UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightLight]]];
    plus.tintColor = IGTPalette(IGTPaletteDim);
    plus.center = CGPointMake(kCardW / 2, kCardH / 2);
    [card addSubview:plus];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(0, kCardH + 2 * kRing + 6, wrap.bounds.size.width, 22)];
    name.text = @"Add Theme";
    name.textAlignment = NSTextAlignmentCenter;
    name.textColor = IGTPalette(IGTPaletteDim);
    name.font = [UIFont systemFontOfSize:17];
    [wrap addSubview:name];
    wrap.isAccessibilityElement = YES;
    wrap.accessibilityLabel = @"Add Theme";
    wrap.accessibilityTraits = UIAccessibilityTraitButton;
    __weak UIView *weakWrap = wrap;
    IGTBlockTarget *tap = [IGTBlockTarget new];
    tap.block = ^(id g) { IGTAddThemeMenu(nav, weakWrap); };
    IGTOnGesture(wrap, [UITapGestureRecognizer new], tap);
    return wrap;
}

static UIView *IGTThemeCards(UINavigationController *nav) {
    UIScrollView *scroll = [UIScrollView new];
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.alwaysBounceHorizontal = YES;
    NSString *current = IGTCurrentTheme()[@"id"];
    CGFloat x = 14, gap = 8;
    UIView *selectedCard;
    NSMutableArray *cards = [NSMutableArray array];
    for (NSDictionary *t in IGTAllThemes()) {
        UIView *card = IGTThemeCard(t, [t[@"id"] isEqual:current], nav);
        if ([t[@"id"] isEqual:current]) selectedCard = card;
        [cards addObject:card];
    }
    [cards addObject:IGTAddThemeCard(nav)];
    for (UIView *card in cards) {
        card.frame = (CGRect){CGPointMake(x, 4), card.bounds.size};
        [scroll addSubview:card];
        x += card.bounds.size.width + gap;
    }
    scroll.contentSize = CGSizeMake(x - gap + 14, kCardH + 2 * kRing + 60);
    [scroll.heightAnchor constraintEqualToConstant:scroll.contentSize.height].active = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ [scroll scrollRectToVisible:CGRectInset(selectedCard.frame, -14, 0) animated:NO]; });
    return scroll;
}

#pragma mark - Page rows

static NSDictionary *IGTChatThemesRow(void) {
    return @{ @"title": @"Chat Themes", @"icon": @"paintbrush.pointed", @"subtitle": @"Background and bubble colors for your chats",
              @"page": [^{ return IGTChatThemesPage(); } copy],
              @"detail": [^{ return IGTChatThemeColors() ? @"On" : @"Off"; } copy] };
}

static NSDictionary *IGTFontsRow(void) {
    return @{ @"title": @"Fonts", @"icon": @"textformat", @"badge": @"New", @"subtitle": @"Import fonts or get them from Google Fonts",
              @"page": [^{ return IGTFontsPage(); } copy],
              @"detail": [^{ return IGTString(@"appFont").length ? IGTString(@"appFont") : @"System"; } copy] };
}

static NSArray<NSDictionary *> *IGTChatThemesPage(void) {
    IGTChoices chatThemes = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"default", @"Instagram default"]];
        for (NSArray *p in IGTChatThemePresets()) [rows addObject:@[p[0], p[1]]];
        [rows addObject:@[@"custom", @"Custom colors"]];
        return (NSArray *)rows;
    };
    NSArray *items = @[
        @{ @"key": @"chatTheme", @"title": @"Chat Theme", @"icon": @"paintbrush", @"default": @"default", @"choices": chatThemes },
        @{ @"key": @"chatThemeBackground", @"title": @"Custom Background", @"default": @"#101828", @"color": @YES },
        @{ @"key": @"chatThemeAccent", @"title": @"Custom Bubbles and Accent", @"default": @"#8B5CF6", @"color": @YES },
    ];
    NSMutableArray *patterns = [NSMutableArray array];
    for (NSArray<NSString *> *p in IGTChatPatterns()) {
        NSString *name = p[0], *title = p[1];
        __block BOOL busy = NO;
        [patterns addObject:@{ @"title": title, @"icon": @"square.grid.3x3",
            @"detail": [^{ return busy ? @"Downloading…" : IGTChatPattern(name) ? @"Delete" : @"Download"; } copy],
            @"action": [^(UINavigationController *nav) {
                if (busy) return;
                if (IGTChatPattern(name)) {
                    IGTConfirm([NSString stringWithFormat:@"Delete the %@ background?", title], @"Delete", ^{
                        [NSFileManager.defaultManager removeItemAtURL:IGTChatPatternFile(name) error:nil];
                        [IGTChatPatternCache() removeObjectForKey:name];
                        IGTRefresh(nav);
                    });
                    return;
                }
                busy = YES;
                IGTRefresh(nav);
                IGTDownloadChatPattern(name, ^(BOOL ok) {
                    busy = NO;
                    if (!ok) IGTToast(@"Download failed");
                    IGTRefresh(nav);
                });
            } copy] }];
    }
    return @[ @{ @"footer": @"Applies to every chat you open next, in all your themes.", @"items": items },
              @{ @"title": @"Backgrounds", @"items": patterns,
                 @"footer": @"Starry Night, Ocean Waves, Garden and Doodles show their pattern once you download it here. Nothing downloads unless you tap Download." } ];
}

static NSArray<NSDictionary *> *IGTFontsPage(void) {
    IGTChoices fonts = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"System (default)"]];
        for (NSString *f in [UIFont.familyNames sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
            [rows addObject:@[f, f]];
        return (NSArray *)rows;
    };
    IGTChoices fontSizes = ^{
        // Odd factors on purpose: scaled sizes rarely land on a size Instagram asks for itself (see Appearance.xm).
        return @[@[@"0.88", @"Smallest"], @[@"0.94", @"Small"], @[@"1", @"Default"], @[@"1.06", @"Large"],
                 @[@"1.12", @"Larger"], @[@"1.18", @"Largest"]];
    };
    return @[ @{ @"footer": @"The app font and size apply after you restart Instagram. Each theme keeps its own font.", @"items": @[
        @{ @"key": @"appFont", @"title": @"App Font", @"icon": @"textformat", @"default": @"", @"choices": fonts },
        @{ @"key": @"fontSize", @"title": @"Font Size", @"icon": @"textformat.size", @"default": @"1", @"choices": fontSizes },
        @{ @"title": @"Google Fonts", @"icon": @"globe", @"subtitle": @"Get them from Google Fonts or your server",
           @"action": [^(UINavigationController *nav) { [nav pushViewController:IGTGoogleFontsViewController() animated:YES]; } copy] },
        @{ @"title": @"Import Fonts", @"icon": @"square.and.arrow.down", @"subtitle": @".ttf or .otf files from Files",
           @"action": [^(UINavigationController *nav) { IGTImportFonts(nav, ^{ IGTRefresh(nav); }); } copy] },
    ] } ];
}

static NSArray<NSDictionary *> *IGTCustomizePage(void) {
    NSDictionary *current = IGTCurrentTheme();
    IGTChoices appearance = ^{ return @[@[@"system", @"System"], @[@"light", @"Light"], @[@"dark", @"Dark"]]; };
    IGTChoices keyboard = ^{ return @[@[@"", @"Match Background"], @[@"light", @"Light"], @[@"dark", @"Dark"]]; };
    IGTChoices icons = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"Default"]];
        NSDictionary *alt = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"][@"CFBundleAlternateIcons"];
        for (NSString *name in [alt.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
            [rows addObject:@[name, name]];
        return (NSArray *)rows;
    };
    NSMutableArray *items = [@[
        @{ @"key": @"appearance", @"title": @"Background", @"icon": @"circle.lefthalf.filled", @"default": @"system", @"choices": appearance },
        @{ @"key": @"trueBlack", @"title": @"Pure Black (OLED)", @"icon": @"moon", @"subtitle": @"Black instead of dark gray in dark mode",
           @"default": @YES },
    ] mutableCopy];
    [items insertObject:@{ @"key": @"themeColors", @"title": @"Theme Colors Everywhere", @"icon": @"paintpalette",
                           @"subtitle": @"Backgrounds and buttons use the chat theme's colors", @"default": @NO } atIndex:1];
    if (gIGTKeyboardHooked)
        [items addObject:@{ @"key": @"keyboard", @"title": @"Keyboard", @"icon": @"keyboard", @"default": @"", @"choices": keyboard }];
    [items addObject:@{ @"key": @"appIcon", @"title": @"App Icon", @"icon": @"app.dashed", @"default": @"", @"choices": icons }];
    NSString *footer = [current[@"builtIn"] boolValue]
        ? [NSString stringWithFormat:@"%@ is built in: changing anything here makes your own copy and uses it.", current[@"name"]]
        : [NSString stringWithFormat:@"Changes save into %@. Pure black reaches every screen after you restart Instagram.", current[@"name"]];
    return @[
        @{ @"title": current[@"name"] ?: @"", @"footer": footer, @"items": items },
        @{ @"title": @"Shared by All Themes", @"items": @[ IGTChatThemesRow(), IGTFontsRow() ] },
    ];
}

static NSArray<NSDictionary *> *IGTDayNightPage(void) {
    IGTChoices themes = ^{
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *t in IGTAllThemes()) [rows addObject:@[t[@"id"], t[@"name"]]];
        return (NSArray *)rows;
    };
    IGTChoices hours = ^{
        NSMutableArray *rows = [NSMutableArray array];
        for (int h = 0; h < 24; h++) [rows addObject:@[[NSString stringWithFormat:@"%d", h], [NSString stringWithFormat:@"%02d:00", h]]];
        return (NSArray *)rows;
    };
    return @[
        @{ @"footer": @"GRx switches theme at these hours while Instagram is open, and whenever you open it.", @"items": @[
            @{ @"key": @"dayNight", @"title": @"Day & Night", @"icon": @"sun.max", @"default": @NO },
        ] },
        @{ @"title": @"Day", @"items": @[
            @{ @"key": @"dayTheme", @"title": @"Theme", @"icon": @"sun.max", @"default": @"blossom", @"choices": themes },
            @{ @"key": @"dayStart", @"title": @"Starts At", @"icon": @"sunrise", @"default": @"7", @"choices": hours },
        ] },
        @{ @"title": @"Night", @"items": @[
            @{ @"key": @"nightTheme", @"title": @"Theme", @"icon": @"moon", @"default": @"my", @"choices": themes },
            @{ @"key": @"nightStart", @"title": @"Starts At", @"icon": @"sunset", @"default": @"19", @"choices": hours },
        ] },
    ];
}

NSArray<NSDictionary *> *IGTThemesPage(void) {
    return @[
        @{ @"footer": @"Tap a theme to use it, touch and hold for more. Add Theme makes a new one or imports one.",
           @"items": @[ @{ @"view": [^(UINavigationController *nav) { return IGTThemeCards(nav); } copy] } ] },
        @{ @"title": @"Current Theme", @"footer": @"A built-in theme can't be changed: customizing it makes your own copy and uses it.",
           @"items": @[
            @{ @"title": @"Customize", @"icon": @"slider.horizontal.3", @"subtitle": @"Background, keyboard, chat theme, fonts and icon",
               @"page": [^{ return IGTCustomizePage(); } copy], @"detail": [^{ return IGTCurrentThemeName(); } copy] },
        ] },
        @{ @"items": @[
            @{ @"title": @"Day & Night", @"icon": @"sun.max", @"badge": @"New", @"subtitle": @"Switch between two themes at set times",
               @"page": [^{ return IGTDayNightPage(); } copy], @"detail": [^{ return IGTOnOff(@"dayNight"); } copy] },
        ] },
        @{ @"title": @"Libraries", @"footer": @"The font and chat theme you pick are saved into the theme in use.", @"items": @[
            IGTFontsRow(),
            IGTChatThemesRow(),
        ] },
    ];
}
