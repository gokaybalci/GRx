// Stories Archive page: keep your stories and their viewers after 48 hours.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTStoriesArchivePage(void) {
    return @[
        @{ @"items": @[
            @{ @"title": @"Open Stories Archive", @"icon": @"clock.arrow.circlepath",
               @"action": [^(UINavigationController *nav) { IGTOpenStoriesArchive(nav); } copy] },
        ] },
        @{ @"items": @[
            @{ @"key": @"keepStoryViewers", @"title": @"Keep Story Viewers", @"default": @YES,
               @"subtitle": @"Saves your stories and their viewers so you can see them after 48 hours." },
            @{ @"key": @"pinStarredViewers", @"title": @"Pin Starred Viewers", @"default": @YES,
               @"subtitle": @"Shows your starred people at the top of the viewers list, so you see who viewed and who didn't." },
            @{ @"info": @"When Instagram shows you one of your own stories, GRx saves it with a thumbnail and loads its viewers "
                        "the way Instagram's own viewers list does. Open Stories Archive to see every saved story and who "
                        "viewed it, even after Instagram stops showing viewers at 48 hours.\n\n"
                        "Tap a person in a viewers list to star them. Starred people are pinned at the top of every story, "
                        "with Viewed or Didn't view.\n\n"
                        "Everything stays on this iPhone." },
        ] },
        @{ @"title": @"After Story Expires", @"items": @[
            @{ @"key": @"autoUpdateViewers", @"title": @"Update Viewers Automatically", @"default": @YES,
               @"subtitle": @"Updates the viewers of stories that just expired, before Instagram hides them." },
            @{ @"key": @"starredViewerAlert", @"title": @"Alert for Starred Viewers", @"default": @NO,
               @"subtitle": @"Get an alert when a starred person views your story." },
        ], @"footer": @"Instagram hides viewers 48 hours after you post. Each time you open Instagram, GRx updates the viewers "
                      "of stories that just expired, so your saved list is complete." },
        @{ @"title": @"See Also", @"items": @[
            @{ @"title": @"Search Viewers", @"page": [^{ return IGTStoriesPage(); } copy] },
        ] },
    ];
}
