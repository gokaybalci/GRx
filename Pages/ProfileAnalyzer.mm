// Profile Analyzer page: followers, unfollowers, not following back.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTProfileAnalyzerPage(void) {
    return @[
        @{ @"footer": @"IGG checks your followers once a day while Instagram is open, slowly, like scrolling the list. Accounts over 10,000 followers can't be tracked. Nothing is sent anywhere.",
           @"items": @[
            @{ @"key": @"followTracker", @"title": @"Track Unfollowers", @"default": @YES },
            @{ @"title": @"Unfollowers and Not Following Back", @"action": [^(UINavigationController *nav) { IGTShowFollowReport(nav); } copy] },
            @{ @"title": @"Check Now", @"action": [^(UINavigationController *nav) { IGTRunFollowScan(YES); } copy] },
            @{ @"title": @"Reset Follower Data", @"action": [^(UINavigationController *nav) {
                IGTConfirm(@"Delete all saved follower scans?", @"Delete", ^{ IGTResetFollowData(); IGTToast(@"Follower data deleted"); });
            } copy] },
        ] },
    ];
}
