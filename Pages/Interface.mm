// Interface page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTInterfacePage(void) {
    return @[
        @{ @"title": @"Tab Bar", @"items": @[
            @{ @"key": @"hideTabExplore", @"title": @"Hide Explore", @"default": @NO },
            @{ @"key": @"hideTabReels", @"title": @"Hide Reels", @"default": @NO },
            @{ @"key": @"hideTabCreate", @"title": @"Hide Create", @"default": @NO },
            @{ @"key": @"hideTabInbox", @"title": @"Hide Messages", @"default": @NO },
            @{ @"key": @"tabBarStyle", @"title": @"Style", @"default": @"floating",
               @"choices": ^{ return @[@[@"floating", @"Floating"], @[@"classic", @"Classic"]]; } },
        ] },
        @{ @"title": @"Floating Bar", @"footer": @"Only applies to the Floating style.", @"items": @[
            @{ @"key": @"tabBarSize", @"title": @"Size", @"default": @1.0, @"slider": @[@0.8, @1.3] },
            @{ @"key": @"tabBarBlur", @"title": @"Blur", @"default": @1.0, @"slider": @[@0, @1] },
            @{ @"key": @"tabBarColor", @"title": @"Color", @"default": @"#1C1C1E", @"color": @YES },
        ] },
    ];
}
