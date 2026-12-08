// Privacy page: seen receipts, typing, banners, links.
#import "../IGT.h"

static NSString *IGTListCount(NSString *key) {
    return [NSString stringWithFormat:@"%lu", (unsigned long)[IGTPrivacyList(key) count]];
}

// The chosen entries (tap to remove), then recently seen ones that aren't chosen (tap to add).
static NSArray<NSDictionary *> *IGTPickListPage(NSString *key, NSString *recentKey, NSString *recentTitle, NSString *footer) {
    NSDictionary<NSString *, NSString *> *chosen = IGTPrivacyList(key);
    NSMutableArray *picked = [NSMutableArray array], *recent = [NSMutableArray array];
    for (NSString *id_ in [chosen keysSortedByValueUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
        [picked addObject:@{ @"title": chosen[id_], @"icon": @"checkmark.circle.fill",
            @"action": [^(UINavigationController *nav) { IGTPrivacyListSet(key, id_, nil); } copy] }];
    for (NSArray<NSString *> *r in IGTPrivacyRecent(recentKey)) {
        if (chosen[r[0]]) continue;
        NSString *id_ = r[0], *name = r[1];
        [recent addObject:@{ @"title": name, @"icon": @"plus.circle",
            @"action": [^(UINavigationController *nav) { IGTPrivacyListSet(key, id_, name); } copy] }];
    }
    return @[
        @{ @"title": @"Added", @"footer": picked.count ? @"Tap to remove." : @"Nothing added yet.", @"items": picked },
        @{ @"title": recentTitle, @"footer": footer, @"items": recent },
    ];
}

NSArray<NSDictionary *> *IGTPrivacyPage(void) {
    IGTChoices dmModes = ^{ return @[ @[@"off", @"Off"], @[@"all", @"All Chats"] ]; };
    IGTChoices seenButton = ^{ return @[ @[@"off", @"Off"], @[@"button", @"Mark Seen"] ]; };
    return @[
        @{ @"title": @"Stories", @"items": @[
            @{ @"key": @"noStorySeen", @"title": @"Mark Stories Seen Myself", @"default": @YES,
               @"subtitle": @"Instagram only learns you watched a story when you tap the eye button." },
            @{ @"title": @"Always Mark Seen For…", @"detail": [^{ return IGTListCount(@"storyAlwaysSeen"); } copy],
               @"page": [^{ return IGTPickListPage(@"storyAlwaysSeen", @"storyRecentOwners", @"Recent Stories",
                   @"Accounts whose stories you watched lately. Their stories are marked seen as you watch."); } copy] },
            @{ @"key": @"markSeenOnStoryReply", @"title": @"Mark Seen When I Reply", @"default": @YES },
            @{ @"key": @"markSeenOnStoryLike", @"title": @"Mark Seen When I Like", @"default": @YES },
            @{ @"key": @"rememberWatchedStories", @"title": @"Remember Watched Stories", @"default": @YES,
               @"subtitle": @"Watched stories show as seen on this phone and move to the end of the tray. Instagram is not told." },
            @{ @"info": @"While Mark Stories Seen Myself is on, watching a story doesn't tell Instagram. "
                         "The eye button in the story viewer marks the story you're on as seen.\n\n"
                         "Liking or replying can mark it seen for you, and stories from accounts in Always Mark Seen For… "
                         "are marked seen as usual.\n\n"
                         "Remember Watched Stories keeps track on this phone only, so the tray still shows what you've watched." },
        ] },
        @{ @"title": @"Messages", @"items": @[
            @{ @"key": @"dmSeenMode", @"title": @"Mark Messages Seen Myself", @"default": @"all", @"choices": dmModes },
            @{ @"title": @"Always Send Seen In…", @"detail": [^{ return IGTListCount(@"dmAlwaysSeen"); } copy],
               @"page": [^{ return IGTPickListPage(@"dmAlwaysSeen", @"dmRecentChats", @"Recent Chats",
                   @"Chats you opened lately. Chats you add send seen as usual."); } copy] },
            @{ @"key": @"dmSeenButton", @"title": @"Seen Button in Chats", @"default": @"button", @"choices": seenButton },
            @{ @"title": @"Also Send Seen When…", @"page": [^{ return @[ @{ @"items": @[
                @{ @"key": @"dmSeenOnSend", @"title": @"I Send a Message", @"default": @NO,
                   @"subtitle": @"Marks the chat seen right after you send something." },
            ] } ]; } copy] },
            @{ @"info": @"While Mark Messages Seen Myself is on, opening a chat doesn't send \"Seen\".\n\n"
                         "Tap the eye button at the top right of a chat to mark it seen. "
                         "Chats in Always Send Seen In… send seen as usual." },
        ] },
        @{ @"title": @"Typing", @"items": @[
            @{ @"key": @"hideTyping", @"title": @"Hide That I'm Typing", @"default": @YES,
               @"subtitle": @"Others don't see \"typing…\" while you write." },
        ] },
        @{ @"title": @"Instagram Banners",
           @"footer": @"Hide the banners Instagram shows while the app is open. Messages and activity still arrive, "
                       "and push notifications when the app is closed don't change.", @"items": @[
            @{ @"key": @"hideMessageBanners", @"title": @"Hide Message Banners", @"default": @NO },
            @{ @"key": @"hideActivityBanners", @"title": @"Hide Activity Banners", @"default": @NO,
               @"subtitle": @"Likes, comments, follows and other activity." },
            @{ @"key": @"hideOtherAccountBanners", @"title": @"Hide Other Accounts' Banners", @"default": @NO,
               @"subtitle": @"Anything for an account you're logged into but not using right now." },
        ] },
        @{ @"title": @"Other", @"items": @[
            @{ @"key": @"cleanCopiedLinks", @"title": @"Remove Tracking from Copied Links", @"default": @NO,
               @"subtitle": @"When you copy an Instagram link, tracking parameters (such as igsh, utm_* and others) are removed." },
        ] },
    ];
}
