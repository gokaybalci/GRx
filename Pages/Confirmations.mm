// Confirmations page: ask before likes, follows and calls.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTConfirmationsPage(void) {
    return @[
        @{ @"title": @"Ask Before Liking or Reacting", @"items": @[
            @{ @"key": @"confirmLikes", @"title": @"Liking a Post", @"default": @NO },
            @{ @"key": @"confirmReposts", @"title": @"Reposting a Post", @"default": @NO },
            @{ @"key": @"confirmReelLikes", @"title": @"Liking a Reel", @"default": @NO },
            @{ @"key": @"confirmStoryLikes", @"title": @"Liking a Story", @"default": @NO },
        ] },
        @{ @"title": @"Ask Before Following or Calling", @"items": @[
            @{ @"key": @"confirmCalls", @"title": @"Starting a Call", @"default": @YES },
        ] },
    ];
}
