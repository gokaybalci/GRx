// Ads & Clutter page: one master ads switch, then a sub-page of hide toggles per place.
#import "../IGT.h"
#import <objc/message.h>

BOOL IGTHideAds(NSString *key) { return IGTFlag(@"hideAllAds") || IGTFlag(key); }

// Per-place ad switch, only listed while Hide All Ads is off (it covers them all when on).
static NSArray *IGTAdRow(NSString *key, NSString *title) {
    return IGTFlag(@"hideAllAds") ? @[] : @[ @{ @"key": key, @"title": title, @"default": @NO } ];
}

static NSDictionary *IGTPlace(NSString *title, NSString *footer, NSArray *items) {
    IGTPageBlock page = ^{ return @[ footer.length ? @{ @"items": items, @"footer": footer } : @{ @"items": items } ]; };
    IGTDetailBlock detail = ^NSString * {
        int n = 0;
        for (NSDictionary *item in page().firstObject[@"items"]) if (IGTFlag(item[@"key"])) n++;
        return n ? [NSString stringWithFormat:@"%d hidden", n] : @"None";
    };
    return @{ @"title": title, @"page": page, @"detail": detail };
}

// Switch rows don't redraw their page; show or hide the per-place ad rows when the master flips.
static void IGTWatchMasterSwitch(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:@"hideAllAds"
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIViewController *top = IGTTopViewController();
                if ([top isKindOfClass:UINavigationController.class]) top = ((UINavigationController *)top).topViewController;
                SEL reload = NSSelectorFromString(@"reload");
                if ([NSStringFromClass(top.class) isEqualToString:@"IGTPageController"] && [top respondsToSelector:reload])
                    ((void (*)(id, SEL))objc_msgSend)(top, reload);
            });
        }];
    });
}

NSArray<NSDictionary *> *IGTAdsPage(void) {
    IGTWatchMasterSwitch();
    BOOL all = IGTFlag(@"hideAllAds");
    return @[
        @{ @"title": @"Ads",
           @"footer": all ? @"Hides sponsored posts, stories, reels and Explore ads. Turn off Hide All Ads to pick places."
                          : @"Pick where to hide ads in each place below.",
           @"items": @[
            @{ @"key": @"hideAllAds", @"title": @"Hide All Ads", @"default": @YES },
        ] },
        @{ @"title": @"Hide Clutter In", @"footer": @"Each row shows how many things you hid there.", @"items": @[
            IGTPlace(@"Feed", @"Hidden posts are left out of your feed as it loads.", [IGTAdRow(@"hideSponsoredFeed", @"Sponsored Posts") arrayByAddingObjectsFromArray:@[
                @{ @"key": @"hideSuggestedUsers", @"title": @"Suggested Accounts", @"default": @YES,
                   @"subtitle": @"The \"Suggested for you\" carousels." },
                @{ @"key": @"hideFacebookSuggestions", @"title": @"Facebook Suggestions", @"default": @YES,
                   @"subtitle": @"People you may know from Facebook." },
                @{ @"key": @"hideThreadsPosts", @"title": @"Threads Posts", @"default": @YES },
                @{ @"key": @"hideFeedYourAlgo", @"title": @"Your Algorithm Card", @"default": @YES },
            ]]),
            IGTPlace(@"Reels", @"Takes effect on reels that load after the change.", [IGTAdRow(@"hideReelsAds", @"Reels Ads") arrayByAddingObjectsFromArray:@[
                @{ @"key": @"hideReelsSuggestedUsers", @"title": @"Suggested Accounts", @"default": @YES },
                @{ @"key": @"hideReelsRepost", @"title": @"Repost Button", @"default": @YES },
                @{ @"key": @"hideReelsVisualSearch", @"title": @"Visual Search Button", @"default": @YES },
                @{ @"key": @"hideReelsUpsell", @"title": @"Promo Cards", @"default": @YES,
                   @"subtitle": @"Cards asking you to try other features." },
            ]]),
            IGTPlace(@"Stories", @"Cards between stories are skipped as soon as they show.", [IGTAdRow(@"hideStoryAds", @"Story Ads") arrayByAddingObjectsFromArray:@[
                @{ @"key": @"hideStoryNetego", @"title": @"Suggested Cards Between Stories", @"default": @YES },
                @{ @"key": @"hideStorySuggestedUsers", @"title": @"Suggested Accounts", @"default": @YES },
                @{ @"key": @"hideStoryTrending", @"title": @"Trending Prompts", @"default": @YES },
                @{ @"key": @"hideStoryMusic", @"title": @"Music Suggestions", @"default": @YES,
                   @"subtitle": @"The “Share what's on repeat to your story” card." },
                @{ @"key": @"hideStoryInjected", @"title": @"Stories From People You Don't Follow", @"default": @YES,
                   @"subtitle": @"Suggested stories added to your story tray." },
            ]]),
            IGTPlace(@"Explore", @"Takes effect next time Explore loads.", [IGTAdRow(@"hideExploreAds", @"Explore Ads") arrayByAddingObjectsFromArray:@[
                @{ @"key": @"hideExploreMegaphone", @"title": @"Promo Banner", @"default": @YES },
            ]]),
            IGTPlace(@"Profiles", @"", @[
                @{ @"key": @"hideThreadsButton", @"title": @"Threads Button", @"default": @YES },
            ]),
            IGTPlace(@"Chats", @"", @[
                @{ @"key": @"hideChatCallButtons", @"title": @"Call Buttons", @"default": @YES },
                @{ @"key": @"hideBlendButton", @"title": @"Blend Button", @"default": @YES },
                @{ @"key": @"hideInboxIntros", @"title": @"Feature Intros", @"default": @YES,
                   @"subtitle": @"The \"Introducing the Instagram map\" and \"Introducing instants\" sheets in your chats list, and the group chat tip and link note when sharing." },
                @{ @"key": @"hideInstantsStack", @"title": @"Instants Corner Stack", @"default": @YES,
                   @"subtitle": @"The floating Instants photos at the side of your chats list. Takes effect when the chats list reopens." },
            ]),
            IGTPlace(@"Meta AI", @"", @[
                @{ @"key": @"hideMetaAI", @"title": @"On Posts", @"default": @YES },
                @{ @"key": @"hideMetaAISearch", @"title": @"In the Search Bar", @"default": @YES },
                @{ @"key": @"hideMetaAIStories", @"title": @"Cards Between Stories", @"default": @YES },
            ]),
            IGTPlace(@"More", @"", @[
                @{ @"key": @"hideThreadsNotifications", @"title": @"Threads Notifications", @"default": @YES,
                   @"subtitle": @"Threads items in your activity." },
                @{ @"key": @"hideSurveys", @"title": @"Surveys", @"default": @YES,
                   @"subtitle": @"Feedback questions in the feed and reels." },
                @{ @"key": @"hideRepostIntro", @"title": @"Repost Intro", @"default": @YES,
                   @"subtitle": @"The \"You reposted this reel\" sheet after each repost." },
            ]),
        ] },
    ];
}
