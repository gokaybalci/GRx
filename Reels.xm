// Reels: play the next reel when one finishes, a playback speed for videos, and a daily limit.
#import "IGT.h"
#import <AVFoundation/AVFoundation.h>

@interface IGSundialVideoPlaybackView : UIView @end
@interface IGSundialViewerVerticalUFI : UIView @end

static float gVideoSpeed = 1; // read at launch: players pick their rate when they start

// Scroll the reels list to the item after the cell containing `view`.
static void IGTAdvanceReel(UIView *view) {
    UIView *v = view;
    while (v && ![v isKindOfClass:UICollectionViewCell.class]) v = v.superview;
    UICollectionViewCell *cell = (UICollectionViewCell *)v;
    while (v && ![v isKindOfClass:UICollectionView.class]) v = v.superview;
    UICollectionView *list = (UICollectionView *)v;
    NSIndexPath *ip = cell ? [list indexPathForCell:cell] : nil;
    if (!ip) return;
    NSIndexPath *next = nil;
    if (ip.item + 1 < [list numberOfItemsInSection:ip.section]) next = [NSIndexPath indexPathForItem:ip.item + 1 inSection:ip.section];
    else if (ip.section + 1 < list.numberOfSections && [list numberOfItemsInSection:ip.section + 1] > 0)
        next = [NSIndexPath indexPathForItem:0 inSection:ip.section + 1];
    if (next) [list scrollToItemAtIndexPath:next atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:YES];
}

#pragma mark - Daily limit

static NSString *const kLimitDayKey = @"igg.reelsLimit.day";
static NSString *const kLimitCountKey = @"igg.reelsLimit.count";
static NSString *const kLimitExtraKey = @"igg.reelsLimit.extra";
static const NSInteger kExtraReels = 10;
static NSMutableSet *gCountedToday; // reel ids counted this launch, so scrolling back doesn't recount
static BOOL gLimitAlertShowing;

static NSString *IGTToday(void) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"yyyy-MM-dd";
    return [f stringFromDate:NSDate.date];
}

// Count a reel once per day; returns YES when it's over the limit.
static BOOL IGTCountReel(id media) {
    NSInteger limit = IGTString(@"reelsDailyLimit").integerValue;
    if (limit <= 0 || !media) return NO;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (![[d stringForKey:kLimitDayKey] isEqualToString:IGTToday()]) {
        [d setObject:IGTToday() forKey:kLimitDayKey];
        [d setInteger:0 forKey:kLimitCountKey];
        [d setInteger:0 forKey:kLimitExtraKey];
        [gCountedToday removeAllObjects];
    }
    id pk = [media respondsToSelector:@selector(igapiPk)] ? [media performSelector:@selector(igapiPk)] : nil;
    id reelId = pk ?: [NSValue valueWithNonretainedObject:media];
    if (![gCountedToday containsObject:reelId]) {
        [gCountedToday addObject:reelId];
        [d setInteger:[d integerForKey:kLimitCountKey] + 1 forKey:kLimitCountKey];
    }
    return [d integerForKey:kLimitCountKey] > limit + [d integerForKey:kLimitExtraKey];
}

static void IGTShowLimitReached(void) {
    UIViewController *top = IGTTopViewController();
    if (gLimitAlertShowing || !top) return;
    gLimitAlertShowing = YES;
    NSInteger count = [NSUserDefaults.standardUserDefaults integerForKey:kLimitCountKey];
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"Reels limit reached"
                         message:[NSString stringWithFormat:@"You've watched %ld reels today. The count starts over at midnight.", (long)count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Watch %ld more", (long)kExtraReels]
                                              style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        [d setInteger:[d integerForKey:kLimitExtraKey] + kExtraReels forKey:kLimitExtraKey];
        gLimitAlertShowing = NO;
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Stop" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        gLimitAlertShowing = NO;
        UIViewController *reels = IGTTopViewController();
        // Leave the reels viewer: pop if pushed, dismiss if presented; the Reels tab itself stays.
        if (reels.navigationController.viewControllers.count > 1) [reels.navigationController popViewControllerAnimated:YES];
        else if (reels.presentingViewController) [reels dismissViewControllerAnimated:YES completion:nil];
    }]];
    [top presentViewController:alert animated:YES completion:nil];
}

%group ReelsLimit
%hook IGSundialViewerVerticalUFI
- (void)configureWithMedia:(id)media interactionCountVisibilityHelper:(id)helper {
    %orig;
    if (IGTCountReel(media)) dispatch_async(dispatch_get_main_queue(), ^{ IGTShowLimitReached(); });
}
%end
%end

%group AutoAdvance
%hook IGSundialVideoPlaybackView
- (void)videoPlayerDidLoop:(id)player {
    %orig;
    UIView *view = (UIView *)self;
    if (!IGTFlag(@"reelsAutoAdvance") || !view.window) return;
    __weak UIView *weakSelf = view;
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakSelf) IGTAdvanceReel(weakSelf); });
}
%end
%end

%group Speed
%hook AVPlayer
- (void)setRate:(float)rate {
    %orig(rate > 0 ? rate * gVideoSpeed : rate);
}
- (void)play {
    %orig;
    [self setRate:1]; // play may start at 1x without going through setRate:; this applies the speed
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class playback = objc_getClass("_TtC30IGSundialCommonUIVideoPlayback26IGSundialVideoPlaybackView");
    if (IGTCanHook(playback, @selector(videoPlayerDidLoop:), @"reels auto-advance"))
        %init(AutoAdvance, IGSundialVideoPlaybackView = playback);

    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reels limit")) {
        gCountedToday = [NSMutableSet set];
        %init(ReelsLimit, IGSundialViewerVerticalUFI = reelUFI);
    }

    gVideoSpeed = IGTString(@"videoSpeed").floatValue ?: 1;
    if (gVideoSpeed != 1 && IGTCanHook(AVPlayer.class, @selector(setRate:), @"video speed")
        && IGTCanHook(AVPlayer.class, @selector(play), @"video speed")) %init(Speed);
}
