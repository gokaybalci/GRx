// Profiles page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTProfilesPage(void) {
    return @[
        @{ @"title": @"Follow Status", @"footer": @"Shows whether someone follows you back.", @"items": @[
            @{ @"key": @"followsYouLabel", @"title": @"On Profiles", @"default": @YES },
        ] },
        @{ @"items": @[
            @{ @"key": @"profilePhotoZoom", @"title": @"Double-Tap to Zoom Profile Photo", @"default": @YES },
        ] },
    ];
}
