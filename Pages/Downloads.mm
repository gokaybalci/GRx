// Downloads page: action buttons, quality, saving.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTDownloadsPage(void) {
    IGTChoices qualities = ^{ return @[@[@"best", @"High"], @[@"smaller", @"Smaller file"]]; };
    return @[
        @{ @"title": @"Quality", @"items": @[
            @{ @"key": @"downloadQuality", @"title": @"Video Quality", @"default": @"best", @"choices": qualities },
        ] },
        @{ @"title": @"Saving to Photos", @"items": @[
            @{ @"key": @"confirmDownloads", @"title": @"Ask Before Saving", @"default": @YES },
        ] },
    ];
}
