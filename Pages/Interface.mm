// Interface page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTInterfacePage(void) {
    return @[
        @{ @"title": @"Tab Bar", @"items": @[
            @{ @"key": @"hideTabExplore", @"title": @"Hide Explore", @"default": @NO },
            @{ @"key": @"hideTabReels", @"title": @"Hide Reels", @"default": @NO },
            @{ @"key": @"hideTabCreate", @"title": @"Hide Create", @"default": @NO },
            @{ @"key": @"hideTabInbox", @"title": @"Hide Messages", @"default": @NO },
        ] },
    ];
}
