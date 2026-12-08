// Privacy page: seen receipts, typing, screenshots.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTPrivacyPage(void) {
    return @[
        @{ @"title": @"Stories", @"items": @[
            @{ @"key": @"noStorySeen", @"title": @"Mark Stories Seen Myself", @"default": @YES,
               @"subtitle": @"Instagram only learns you watched a story when you tap the eye button." },
            @{ @"key": @"markSeenOnStoryLike", @"title": @"Mark Seen When I Like", @"default": @YES },
        ] },
        @{ @"title": @"Typing", @"items": @[
            @{ @"key": @"hideTyping", @"title": @"Hide That I'm Typing", @"default": @YES },
        ] },
    ];
}
