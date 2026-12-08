// Reels page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTReelsPage(void) {
    IGTChoices speeds = ^{
        return @[@[@"1", @"Normal"], @[@"1.25", @"1.25×"], @[@"1.5", @"1.5×"], @[@"1.75", @"1.75×"], @[@"2", @"2×"], @[@"0.75", @"0.75×"]];
    };
    IGTChoices reelLimits = ^{
        return @[@[@"0", @"Off"], @[@"25", @"25 a day"], @[@"50", @"50 a day"], @[@"100", @"100 a day"], @[@"200", @"200 a day"]];
    };
    return @[
        @{ @"title": @"Watching", @"items": @[
            @{ @"key": @"reelsAutoAdvance", @"title": @"Play the Next Reel When One Ends", @"default": @YES },
            @{ @"key": @"videoSpeed", @"title": @"Video Speed", @"subtitle": @"Applies after you restart Instagram.", @"default": @"1", @"choices": speeds },
            @{ @"key": @"reelsDailyLimit", @"title": @"Reels Limit", @"default": @"0", @"choices": reelLimits },
        ] },
    ];
}
