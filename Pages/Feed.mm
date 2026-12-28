// Feed page.
#import "../IGT.h"

// Label of the picked choice, for a sub-page row's detail.
static IGTDetailBlock IGTChoiceDetail(NSString *key, IGTChoices choices) {
    return ^NSString *{
        for (NSArray<NSString *> *c in choices()) if ([c[0] isEqualToString:IGTString(key)]) return c[1];
        return @"";
    };
}

NSArray<NSDictionary *> *IGTFeedPage(void) {
    IGTChoices actionTaps = ^{ return @[@[@"menu", @"Show Menu"], @[@"download", @"Download"], @[@"repost", @"Repost"],
                                        @[@"expand", @"Expand"], @[@"caption", @"Copy Caption"]]; };
    IGTChoices headerTaps = ^{ return @[@[@"menu", @"Show Menu"], @[@"settings", @"Open Settings"]]; };
    IGTChoices buttonStates = ^{ return @[@[@"show", @"Show"], @[@"count", @"Hide Count"], @[@"hide", @"Hide"]]; };
    IGTChoices saveStates = ^{ return @[@[@"show", @"Show"], @[@"hide", @"Hide"]]; };
    IGTPageBlock actionMenu = ^{
        return @[
            @{ @"items": @[
                @{ @"key": @"actionButtonTap", @"title": @"When Tapped", @"default": @"menu", @"choices": actionTaps },
            ] },
            @{ @"title": @"In the Menu", @"items": @[
                @{ @"key": @"actionMenuDownload", @"title": @"Download", @"icon": @"arrow.down.circle", @"default": @YES },
                @{ @"key": @"actionMenuRepost", @"title": @"Repost", @"icon": @"arrow.2.squarepath", @"default": @YES },
                @{ @"key": @"actionMenuExpand", @"title": @"Expand", @"icon": @"arrow.up.left.and.arrow.down.right", @"default": @YES },
                @{ @"key": @"actionMenuCaption", @"title": @"Copy Caption", @"icon": @"doc.on.doc", @"default": @YES },
            ] },
        ];
    };
    IGTPageBlock headerMenu = ^{
        return @[
            @{ @"items": @[
                @{ @"key": @"headerButtonTap", @"title": @"When Tapped", @"default": @"menu", @"choices": headerTaps },
            ] },
            @{ @"title": @"In the Menu", @"items": @[
                @{ @"key": @"headerMenuAnalyzer", @"title": @"Profile Analyzer", @"icon": @"person.crop.rectangle", @"default": @YES },
                @{ @"key": @"headerMenuDownloads", @"title": @"Downloads", @"icon": @"arrow.down.circle", @"default": @YES },
                @{ @"key": @"headerMenuSettings", @"title": @"Settings", @"icon": @"gearshape", @"default": @YES },
            ] },
        ];
    };
    IGTPageBlock postButtons = ^{
        return @[
            @{ @"title": @"Buttons", @"items": @[
                @{ @"key": @"postLikeButton", @"title": @"Like", @"icon": @"heart", @"default": @"show", @"choices": buttonStates },
                @{ @"key": @"postCommentButton", @"title": @"Comment", @"icon": @"bubble.right", @"default": @"show", @"choices": buttonStates },
                @{ @"key": @"postRepostButton", @"title": @"Repost", @"icon": @"arrow.2.squarepath", @"default": @"show", @"choices": buttonStates },
                @{ @"key": @"postSendButton", @"title": @"Share", @"icon": @"paperplane", @"default": @"show", @"choices": buttonStates },
                @{ @"key": @"postSaveButton", @"title": @"Save", @"icon": @"bookmark", @"default": @"show", @"choices": saveStates },
            ] },
            @{ @"title": @"Ask Before", @"items": @[
                @{ @"key": @"confirmLikes", @"title": @"Liking a Post", @"default": @NO },
                @{ @"key": @"confirmReposts", @"title": @"Reposting a Post", @"default": @NO },
            ] },
        ];
    };
    return @[
        @{ @"title": @"Buttons", @"items": @[
            @{ @"key": @"downloadButton", @"title": @"Action Button", @"default": @YES,
               @"subtitle": @"Download, repost, expand and copy captions from a button on each post." },
            @{ @"title": @"Customize Menu", @"page": actionMenu, @"detail": IGTChoiceDetail(@"actionButtonTap", actionTaps) },
            @{ @"key": @"actionMenuDate", @"title": @"Show Post Date in Menu", @"default": @NO },
            @{ @"key": @"headerButton", @"title": @"GRx Button in Header", @"default": @YES,
               @"subtitle": @"Opens GRx settings and shortcuts from the top of your feed." },
            @{ @"title": @"Customize Header Menu", @"page": headerMenu, @"detail": IGTChoiceDetail(@"headerButtonTap", headerTaps) },
            @{ @"title": @"Post Buttons", @"page": postButtons,
               @"subtitle": @"Hide buttons or just their counts, and confirm before liking or reposting." },
        ] },
        @{ @"title": @"Posts", @"items": @[
            @{ @"key": @"holdToExpand", @"title": @"Hold Videos to Open in Player", @"subtitle": @"Hold a video in the feed to watch it in the iPhone's own player, with speeds up to 4× in its menu. The video in the feed pauses until you close it.", @"default": @YES },
            @{ @"key": @"disableFeedAutoplay", @"title": @"Don't Autoplay Videos", @"default": @NO },
            @{ @"key": @"hideFullScreenHint", @"title": @"Hide Full Screen Button", @"default": @NO,
               @"subtitle": @"Hide the full screen button that pops up over reels in the feed" },
        ] },
        @{ @"title": @"Comments", @"items": @[
            @{ @"key": @"copyComments", @"title": @"Hold to Copy Comments", @"default": @YES },
        ] },
    ];
}
