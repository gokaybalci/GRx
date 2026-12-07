// Reels: play the next reel when one finishes, and a playback speed for videos.
#import "IGT.h"
#import <AVFoundation/AVFoundation.h>

@interface IGSundialVideoPlaybackView : UIView @end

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
    Class playback = objc_getClass("_TtC30IGSundialCommonUIVideoPlayback26IGSundialVideoPlaybackView");
    if (IGTCanHook(playback, @selector(videoPlayerDidLoop:), @"reels auto-advance"))
        %init(AutoAdvance, IGSundialVideoPlaybackView = playback);

    gVideoSpeed = IGTString(@"videoSpeed").floatValue ?: 1;
    if (gVideoSpeed != 1 && IGTCanHook(AVPlayer.class, @selector(setRate:), @"video speed")
        && IGTCanHook(AVPlayer.class, @selector(play), @"video speed")) %init(Speed);
}
