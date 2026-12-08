// Stories page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTStoriesPage(void) {
    return @[
        @{ @"title": @"Buttons", @"items": @[
            @{ @"key": @"storyButtons", @"title": @"Action Button", @"default": @YES,
               @"subtitle": @"Download and mark-seen buttons on each story." },
        ] },
        @{ @"title": @"See Also", @"items": @[
            @{ @"title": @"Seen Receipts", @"page": [^{ return IGTPrivacyPage(); } copy] },
            @{ @"title": @"Confirmations", @"page": [^{ return IGTConfirmationsPage(); } copy] },
        ] },
    ];
}
