// Ads & Clutter page: ads, suggestions, buttons you don't use.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTAdsPage(void) {
    return @[
        @{ @"title": @"Ads", @"items": @[
            @{ @"key": @"hideSponsoredFeed", @"title": @"Hide Sponsored Posts", @"default": @YES },
            @{ @"key": @"hideReelsAds", @"title": @"Hide Reels Ads", @"default": @YES },
            @{ @"key": @"hideExploreAds", @"title": @"Hide Explore Ads", @"default": @YES },
            @{ @"key": @"hideStoryAds", @"title": @"Skip Story Ads", @"default": @YES },
        ] },
        @{ @"title": @"Hide Clutter", @"items": @[
            @{ @"key": @"hideSuggestedUsers", @"title": @"Suggested Accounts", @"default": @YES },
            @{ @"key": @"hideMetaAI", @"title": @"Meta AI on Posts", @"default": @YES },
            @{ @"key": @"hideThreadsPosts", @"title": @"Threads Posts in the Feed", @"default": @YES },
            @{ @"key": @"hideThreadsNotifications", @"title": @"Threads Notifications in Activity", @"default": @YES },
            @{ @"key": @"hideThreadsButton", @"title": @"Threads Button on Profiles", @"default": @YES },
            @{ @"key": @"hideChatCallButtons", @"title": @"Call Buttons in Chats", @"default": @YES },
            @{ @"key": @"hideBlendButton", @"title": @"Blend Button", @"default": @YES },
        ] },
    ];
}
