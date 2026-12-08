// Themes page: light or dark, fonts, chat themes.
#import "../IGT.h"

// Chat theme presets: id, label, background, accent.
static NSArray<NSArray<NSString *> *> *IGTChatThemePresets(void) {
    return @[
        @[@"midnight", @"Midnight", @"#0B1020", @"#7C9CFF"],
        @[@"ocean", @"Ocean", @"#0E3A4F", @"#4FD1C5"],
        @[@"forest", @"Forest", @"#14261C", @"#7BD389"],
        @[@"sunset", @"Sunset", @"#2B1320", @"#FF8A5B"],
        @[@"rose", @"Rose", @"#FFF1F3", @"#E0497A"],
        @[@"paper", @"Paper", @"#FAF7F0", @"#8A6D3B"],
    ];
}

NSDictionary *IGTChatThemeColors(void) {
    NSString *theme = IGTString(@"chatTheme");
    NSString *bg = nil, *accent = nil;
    if ([theme isEqualToString:@"custom"]) {
        bg = IGTString(@"chatThemeBackground");
        accent = IGTString(@"chatThemeAccent");
    }
    for (NSArray *p in IGTChatThemePresets()) if ([p[0] isEqualToString:theme]) { bg = p[2]; accent = p[3]; }
    UIColor *b = IGTColorFromHex(bg), *a = IGTColorFromHex(accent);
    return (b && a) ? @{ @"background": b, @"accent": a } : nil;
}

NSArray<NSDictionary *> *IGTThemesPage(void) {
    IGTChoices appearance = ^{ return @[@[@"system", @"System"], @[@"light", @"Light"], @[@"dark", @"Dark"]]; };
    IGTChoices fonts = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"System (default)"]];
        for (NSString *f in [UIFont.familyNames sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
            [rows addObject:@[f, f]];
        return (NSArray *)rows;
    };
    IGTChoices chatThemes = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"default", @"Instagram default"]];
        for (NSArray *p in IGTChatThemePresets()) [rows addObject:@[p[0], p[1]]];
        [rows addObject:@[@"custom", @"Custom (colors below)"]];
        return (NSArray *)rows;
    };
    return @[
        @{ @"title": @"Current Theme", @"items": @[
            @{ @"key": @"appearance", @"title": @"Light or Dark", @"icon": @"sun.max", @"default": @"system", @"choices": appearance },
            @{ @"key": @"trueBlack", @"title": @"Pure Black in Dark Mode", @"default": @YES },
        ] },
        @{ @"title": @"Libraries", @"footer": @"App font applies after you restart Instagram. Chat themes apply to chats you open next.",
           @"items": @[
            @{ @"key": @"appFont", @"title": @"App Font", @"icon": @"textformat", @"default": @"", @"choices": fonts },
            @{ @"title": @"Fonts", @"icon": @"textformat.size", @"subtitle": @"Get them from Google Fonts or your server",
               @"action": [^(UINavigationController *nav) { [nav pushViewController:IGTGoogleFontsViewController() animated:YES]; } copy] },
            @{ @"key": @"chatTheme", @"title": @"Chat Theme", @"icon": @"paintbrush", @"default": @"default", @"choices": chatThemes },
            @{ @"key": @"chatThemeBackground", @"title": @"Custom Theme Background", @"default": @"#101828", @"color": @YES },
            @{ @"key": @"chatThemeAccent", @"title": @"Custom Theme Accent", @"default": @"#8B5CF6", @"color": @YES },
        ] },
    ];
}
