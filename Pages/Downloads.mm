// Downloads page: action buttons, quality, saving.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTDownloadsPage(void) {
    IGTChoices photoQualities = ^{ return @[@[@"high", @"High"], @[@"standard", @"Standard"]]; };
    IGTChoices videoQualities = ^{ return @[@[@"best", @"High"], @[@"smaller", @"Medium"]]; };
    IGTChoices progress = ^{ return @[@[@"banner", @"Banner"], @[@"off", @"Off"]]; };
    // Each place owns its button flag; these rows open its page.
    IGTDetailBlock feedButton = ^{ return IGTOnOff(@"downloadButton"); }; // feed and reels share it
    IGTDetailBlock storyButtons = ^{ return IGTOnOff(@"storyButtons"); };
    return @[
        @{ @"title": @"Action Buttons", @"footer": @"Download, repost, expand and copy captions from one button. Each opens that place's settings.",
           @"items": @[
            @{ @"title": @"Feed", @"page": [^{ return IGTFeedPage(); } copy], @"detail": [feedButton copy] },
            @{ @"title": @"Reels", @"page": [^{ return IGTReelsPage(); } copy], @"detail": [feedButton copy] },
            @{ @"title": @"Stories", @"page": [^{ return IGTStoriesPage(); } copy], @"detail": [storyButtons copy] },
            @{ @"title": @"Messages", @"page": [^{ return IGTMessagesPage(); } copy] },
            @{ @"title": @"Profiles", @"page": [^{ return IGTProfilesPage(); } copy] },
            @{ @"key": @"audioDownloadButton", @"title": @"Audio Download Button", @"default": @YES,
               @"subtitle": @"Add a download button on posts, stories, and reels audio page." },
        ] },
        @{ @"title": @"Quality", @"items": @[
            @{ @"key": @"photoQuality", @"title": @"Photo Quality", @"default": @"high", @"choices": photoQualities },
            @{ @"key": @"downloadQuality", @"title": @"Video Quality", @"default": @"best", @"choices": videoQualities },
            @{ @"key": @"originalPhotos", @"title": @"Original-Size Photos", @"default": @YES,
               @"subtitle": @"Fetch the original photo through Instagram's web API when downloading a post. It is often much larger than the version the app is given. Adds one request per post." },
        ] },
        @{ @"title": @"Saving to Photos", @"items": @[
            @{ @"key": @"saveToAlbum", @"title": @"Save to an Album", @"default": @NO,
               @"subtitle": @"Puts saved media in its own IGG album in Photos." },
            @{ @"key": @"warnDuplicates", @"title": @"Warn About Duplicates", @"default": @YES,
               @"subtitle": @"Show a warning when downloading media that was previously saved to Photos." },
            @{ @"key": @"confirmDownloads", @"title": @"Ask Before Saving", @"default": @YES },
        ] },
        @{ @"title": @"While Downloading", @"items": @[
            @{ @"key": @"downloadProgress", @"title": @"Progress", @"default": @"banner", @"choices": progress },
            @{ @"key": @"downloadHaptics", @"title": @"Vibrate", @"default": @YES,
               @"subtitle": @"Subtle vibrations when downloads start, individual downloads finish, and the session completes or fails." },
        ] },
    ];
}
