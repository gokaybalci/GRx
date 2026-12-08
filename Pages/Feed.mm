// Feed page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTFeedPage(void) {
    return @[
        @{ @"title": @"Buttons", @"items": @[
            @{ @"key": @"downloadButton", @"title": @"Action Button", @"default": @YES,
               @"subtitle": @"Download from a button on each post. On reels, long-press the comment button." },
        ] },
        @{ @"title": @"Posts", @"items": @[
            @{ @"key": @"disableFeedAutoplay", @"title": @"Don't Autoplay Videos", @"default": @NO },
        ] },
        @{ @"title": @"Comments", @"items": @[
            @{ @"key": @"copyComments", @"title": @"Hold to Copy Comments", @"default": @YES },
        ] },
    ];
}
