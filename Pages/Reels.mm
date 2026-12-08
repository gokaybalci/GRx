// Reels page.
#import "../IGT.h"

NSString *IGTFormatReelDate(NSDate *date, NSString *format); // Reels.xm
NSString *IGTReelsUsageText(void);          // Reels.xm

static NSArray<NSDictionary *> *IGTReelButtonsPage(void) {
    return @[
        @{ @"title": @"Hide Buttons", @"items": @[
            @{ @"key": @"reelHideLike", @"title": @"Like", @"default": @NO },
            @{ @"key": @"reelHideComment", @"title": @"Comment", @"default": @NO },
            @{ @"key": @"reelHideRepost", @"title": @"Repost", @"default": @NO },
            @{ @"key": @"reelHideShare", @"title": @"Share", @"default": @NO },
            @{ @"key": @"reelHideMore", @"title": @"More Options", @"default": @NO },
            @{ @"key": @"reelHideAudio", @"title": @"Audio", @"default": @NO },
        ] },
        @{ @"title": @"Counts", @"items": @[
            @{ @"key": @"reelHideCounts", @"title": @"Hide Counts", @"subtitle": @"Keeps the buttons, hides the numbers under them.", @"default": @NO },
        ] },
        @{ @"title": @"Ask Before", @"items": @[
            @{ @"key": @"confirmReelLikes", @"title": @"Liking a Reel", @"default": @NO },
            @{ @"key": @"confirmReelReposts", @"title": @"Reposting a Reel", @"default": @NO },
        ] },
    ];
}

static NSArray<NSDictionary *> *IGTPlaybackPage(void) {
    IGTChoices speeds = ^{
        return @[@[@"0.5", @"0.5×"], @[@"0.75", @"0.75×"], @[@"1", @"Normal"], @[@"1.25", @"1.25×"], @[@"1.5", @"1.5×"], @[@"1.75", @"1.75×"], @[@"2", @"2×"]];
    };
    return @[
        @{ @"title": @"Speed", @"footer": @"Also in the reel's action button menu while watching. The speed stays for every reel, even after relaunch.", @"items": @[
            @{ @"key": @"videoSpeed", @"title": @"Video Speed", @"default": @"1", @"choices": speeds },
        ] },
        @{ @"title": @"Playing", @"items": @[
            @{ @"key": @"reelsAutoAdvance", @"title": @"Play the Next Reel When One Ends", @"default": @YES },
        ] },
    ];
}

static NSArray<NSDictionary *> *IGTReelsLimitPage(void) {
    IGTChoices counts = ^{
        return @[@[@"0", @"Off"], @[@"25", @"25 a day"], @[@"50", @"50 a day"], @[@"100", @"100 a day"], @[@"200", @"200 a day"]];
    };
    IGTChoices minutes = ^{
        return @[@[@"0", @"Off"], @[@"15", @"15 min a day"], @[@"30", @"30 min a day"], @[@"60", @"1 hour a day"], @[@"120", @"2 hours a day"]];
    };
    IGTChoices breaks = ^{
        return @[@[@"0", @"Off"], @[@"10", @"Every 10 min"], @[@"20", @"Every 20 min"], @[@"30", @"Every 30 min"]];
    };
    return @[
        @{ @"title": @"Today", @"items": @[
            @{ @"title": @"Daily Usage", @"action": ^(UINavigationController *nav) { IGTToast(IGTReelsUsageText()); },
               @"detail": ^{ return IGTReelsUsageText(); } },
        ] },
        @{ @"title": @"Limits", @"footer": @"When a limit is reached, Reels stops and asks whether to keep going. Counts start over at midnight.", @"items": @[
            @{ @"key": @"reelsDailyLimit", @"title": @"Reels a Day", @"default": @"0", @"choices": counts },
            @{ @"key": @"reelsTimeLimit", @"title": @"Time a Day", @"default": @"0", @"choices": minutes },
        ] },
        @{ @"title": @"Breaks", @"items": @[
            @{ @"key": @"reelsBreakReminder", @"title": @"Break Reminder", @"default": @"0", @"choices": breaks },
        ] },
    ];
}

NSArray<NSDictionary *> *IGTReelsPage(void) {
    IGTChoices menuActions = ^{
        return @[@[@"menu", @"Show Menu"], @[@"download", @"Download"], @[@"repost", @"Repost"], @[@"caption", @"Copy Caption"]];
    };
    IGTChoices dateFormats = ^{
        NSDate *sample = [NSDate dateWithTimeIntervalSinceNow:-3 * 3600];
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *f in @[@"relative", @"ago", @"short", @"full"]) [rows addObject:@[f, IGTFormatReelDate(sample, f)]];
        return (NSArray *)rows;
    };
    return @[
        @{ @"title": @"Buttons", @"items": @[
            @{ @"key": @"reelActionButton", @"title": @"Action Button", @"subtitle": @"Download, repost and copy captions from a button on each reel.", @"default": @YES },
            @{ @"key": @"reelActionTap", @"title": @"Customize Menu", @"default": @"menu", @"choices": menuActions,
               @"subtitle": @"What tapping the button does. Holding it always shows the menu." },
            @{ @"key": @"reelDateInMenu", @"title": @"Show Reel Date in Menu", @"default": @NO },
            @{ @"title": @"Reel Buttons", @"subtitle": @"Hide buttons or just their counts, and confirm before liking or reposting.", @"page": ^{ return IGTReelButtonsPage(); } },
        ] },
        @{ @"title": @"Watching", @"items": @[
            @{ @"title": @"Playback Controls", @"subtitle": @"Change speed while watching a reel. Speed can be kept for every reel, even after relaunch.", @"page": ^{ return IGTPlaybackPage(); } },
            @{ @"key": @"reelHoldToPause", @"title": @"Hold to Pause", @"subtitle": @"Hold a reel to pause it and hide its buttons, like Instagram used to, instead of opening Instagram's options. Holding the left or right edge still plays at 2x.", @"default": @YES },
            @{ @"key": @"reelAlwaysProgress", @"title": @"Always Show Progress Bar", @"subtitle": @"Forces the progress bar to appear on every reel", @"default": @NO },
            @{ @"key": @"showRepostDate", @"title": @"Show Repost Date", @"subtitle": @"Tap a reposter's avatar on a reel to see when they reposted it, when their note expires, and everyone who reposted it.", @"default": @YES },
            @{ @"key": @"reelDateFormat", @"title": @"Date Format", @"default": @"relative", @"choices": dateFormats },
            @{ @"key": @"openLockedReels", @"title": @"Open Password-Locked Reels", @"subtitle": @"Add a button to password-protected reels to view them without entering the code", @"default": @YES },
            @{ @"title": @"Reels Limit", @"subtitle": @"Stop Reels after a number of reels or an amount of time, see your daily usage, and get break reminders.", @"page": ^{ return IGTReelsLimitPage(); } },
        ] },
        @{ @"title": @"Long Videos", @"items": @[
            @{ @"key": @"longVideoActionButton", @"title": @"Action Button", @"subtitle": @"Download, repost and copy captions from a button at the end of the player's bottom bar.", @"default": @YES },
        ] },
    ];
}
