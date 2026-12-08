// Confirmations page: ask before likes, reactions, follows, calls, refreshes and jumps.
#import "../IGT.h"

static IGTChoices IGTTabTapChoices(void) {
    return [^{ return @[ @[@"off", @"Off"], @[@"ask", @"Ask First"], @[@"block", @"Do Nothing"] ]; } copy];
}

NSArray<NSDictionary *> *IGTConfirmationsPage(void) {
    return @[
        @{ @"title": @"Ask Before Liking or Reacting", @"items": @[
            @{ @"key": @"confirmCommentLikes", @"title": @"Liking a Comment", @"default": @NO },
            @{ @"title": @"Liking or Reposting a Post", @"page": [^{ return @[ @{ @"items": @[
                @{ @"key": @"confirmLikes", @"title": @"Liking a Post", @"default": @NO },
                @{ @"key": @"confirmReposts", @"title": @"Reposting a Post", @"default": @NO },
            ] } ]; } copy] },
            @{ @"title": @"Liking or Reposting a Reel", @"page": [^{ return @[ @{ @"items": @[
                @{ @"key": @"confirmReelLikes", @"title": @"Liking a Reel", @"default": @NO },
                @{ @"key": @"confirmReelReposts", @"title": @"Reposting a Reel", @"default": @NO },
            ] } ]; } copy] },
            @{ @"key": @"confirmStoryLikes", @"title": @"Liking a Story", @"default": @NO },
            @{ @"key": @"confirmStoryEmoji", @"title": @"Sending a Story Emoji", @"default": @NO },
            @{ @"key": @"confirmMessageDoubleTap", @"title": @"Double-Tapping a Message", @"default": @NO },
            @{ @"key": @"confirmNoteLikes", @"title": @"Liking a Note", @"default": @YES },
            @{ @"key": @"confirmNoteReactions", @"title": @"Reacting to a Note", @"default": @YES },
        ] },
        @{ @"title": @"Ask Before Following or Calling", @"items": @[
            @{ @"key": @"confirmFollows", @"title": @"Following Someone",
               @"subtitle": @"Tapping Follow, Following or Requested asks first.", @"default": @YES },
            @{ @"key": @"confirmCalls", @"title": @"Starting an Audio Call", @"default": @YES },
            @{ @"key": @"confirmVideoCalls", @"title": @"Starting a Video Call", @"default": @YES },
        ] },
        @{ @"title": @"Ask Before Refreshing or Jumping", @"items": @[
            @{ @"key": @"confirmFeedRefresh", @"title": @"Refreshing the Feed", @"default": @YES },
            @{ @"key": @"homeTabTap", @"title": @"Double-Tapping the Home Tab", @"default": @"off",
               @"choices": IGTTabTapChoices() },
            @{ @"key": @"confirmReelsRefresh", @"title": @"Refreshing Reels", @"default": @YES },
            @{ @"key": @"reelsTabTap", @"title": @"Tapping the Reels Tab", @"default": @"off",
               @"choices": IGTTabTapChoices() },
            @{ @"key": @"confirmScrollToTop", @"title": @"Jumping to the Top",
               @"subtitle": @"Tapping the status bar asks before scrolling to the top.", @"default": @NO },
        ] },
    ];
}
