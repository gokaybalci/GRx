// Reels: action button, hold to pause, reel buttons, speed, password-locked reels, repost dates, limits.
#import "IGT.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>

@interface IGSundialVideoPlaybackView : UIView @end
@interface IGSundialViewerVerticalUFI : UIView
- (void)didTapRepostButton;
@end
@interface IGSundialViewerVideoCell : UIView
- (void)pauseWithReason:(NSInteger)reason;
- (void)playWithReason:(NSInteger)reason;
- (void)setControlOverlayAlpha:(double)alpha shouldUpdateVideoControls:(BOOL)a shouldUpdateSubtitleOverlay:(BOOL)b shouldUpdateGlow:(BOOL)c;
@end
@interface IGMediaOverlayProfileWithPasswordView : UIView
- (void)_didTapSubmitButton;
@end
@interface IGRepostView : UIView @end
@interface IGLongformVideoUFIFooterView : UIView
- (void)didTapRepost;
@end

static float gVideoSpeed = 1; // the videoSpeed setting, refreshed when it changes
static char kActionButtonKey, kHoldStateKey, kUnlockButtonKey;

static id IGTGet(id o, SEL sel) {
    if (![o respondsToSelector:sel] || [o methodSignatureForSelector:sel].methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, sel);
}

#pragma mark - Dates

NSString *IGTFormatReelDate(NSDate *date, NSString *format) {
    if (![date isKindOfClass:NSDate.class]) return nil;
    NSDateFormatter *f = [NSDateFormatter new];
    if ([format isEqualToString:@"ago"]) {
        NSDateComponentsFormatter *c = [NSDateComponentsFormatter new];
        c.unitsStyle = NSDateComponentsFormatterUnitsStyleAbbreviated;
        c.maximumUnitCount = 1;
        c.allowedUnits = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitWeekOfMonth | NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute;
        NSTimeInterval s = fabs(date.timeIntervalSinceNow);
        NSString *span = s < 60 ? @"now" : [c stringFromTimeInterval:s];
        return s < 60 ? span : [NSString stringWithFormat:(date.timeIntervalSinceNow < 0 ? @"%@ ago" : @"in %@"), span];
    }
    if ([format isEqualToString:@"short"]) { f.dateStyle = NSDateFormatterShortStyle; f.timeStyle = NSDateFormatterShortStyle; }
    else if ([format isEqualToString:@"full"]) { f.dateStyle = NSDateFormatterFullStyle; f.timeStyle = NSDateFormatterShortStyle; }
    else { f.dateStyle = NSDateFormatterMediumStyle; f.timeStyle = NSDateFormatterShortStyle; f.doesRelativeDateFormatting = YES; }
    return [f stringFromDate:date];
}

static NSString *IGTReelDate(NSDate *date) { return IGTFormatReelDate(date, IGTString(@"reelDateFormat")); }

static NSDate *IGTMediaDate(id media) {
    id d = IGTGet(media, @selector(takenAtDate)) ?: IGTGet(media, @selector(takenAt));
    return [d isKindOfClass:NSDate.class] ? d : nil;
}

// A toast that wraps, for repost details.
static void IGTInfoToast(NSString *text) {
    UIWindow *window = IGTKeyWindow();
    if (!window || !text.length) return;
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.85];
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    label.layer.cornerRadius = 12;
    label.clipsToBounds = YES;
    CGSize size = [label sizeThatFits:CGSizeMake(window.bounds.size.width - 64, 400)];
    label.frame = CGRectMake(0, 0, size.width + 28, size.height + 20);
    label.center = CGPointMake(CGRectGetMidX(window.bounds), window.safeAreaInsets.top + 20 + label.bounds.size.height / 2);
    [window addSubview:label];
    [UIView animateWithDuration:0.3 delay:4 options:0 animations:^{ label.alpha = 0; }
                     completion:^(BOOL done) { [label removeFromSuperview]; }];
}

#pragma mark - Auto-advance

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

#pragma mark - Limits and usage

static NSString *const kLimitDayKey = @"igg.reelsLimit.day";
static NSString *const kLimitCountKey = @"igg.reelsLimit.count";
static NSString *const kLimitExtraKey = @"igg.reelsLimit.extra";
static NSString *const kLimitSecondsKey = @"igg.reelsLimit.seconds";
static NSString *const kLimitExtraMinutesKey = @"igg.reelsLimit.extraMinutes";
static NSString *const kBreakShownKey = @"igg.reelsLimit.breaksShown";
static const NSInteger kExtra = 10; // reels or minutes granted by "keep going"
static NSMutableSet *gCountedToday; // reel ids counted this launch, so scrolling back doesn't recount
static NSDate *gLastReelAt;
static BOOL gLimitAlertShowing;

static NSString *IGTToday(void) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"yyyy-MM-dd";
    return [f stringFromDate:NSDate.date];
}

static NSUserDefaults *IGTUsageDefaults(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (![[d stringForKey:kLimitDayKey] isEqualToString:IGTToday()]) {
        [d setObject:IGTToday() forKey:kLimitDayKey];
        for (NSString *k in @[kLimitCountKey, kLimitExtraKey, kLimitSecondsKey, kLimitExtraMinutesKey, kBreakShownKey]) [d setInteger:0 forKey:k];
        [gCountedToday removeAllObjects];
    }
    return d;
}

NSString *IGTReelsUsageText(void) {
    NSUserDefaults *d = IGTUsageDefaults();
    return [NSString stringWithFormat:@"%ld reels · %ld min today", (long)[d integerForKey:kLimitCountKey], (long)([d integerForKey:kLimitSecondsKey] / 60)];
}

// Counts a shown reel once a day and adds the time since the previous one; returns YES when over a limit.
// shortcut: watch time is the gap between reels, capped at 3 minutes; good enough for a daily total.
static BOOL IGTCountReel(id media) {
    if (!media) return NO;
    NSUserDefaults *d = IGTUsageDefaults();
    NSDate *now = NSDate.date;
    if (gLastReelAt) [d setInteger:[d integerForKey:kLimitSecondsKey] + (NSInteger)MIN([now timeIntervalSinceDate:gLastReelAt], 180) forKey:kLimitSecondsKey];
    gLastReelAt = now;
    id pk = IGTGet(media, @selector(igapiPk)) ?: IGTGet(media, @selector(pk));
    id reelId = pk ?: [NSValue valueWithNonretainedObject:media];
    if (![gCountedToday containsObject:reelId]) {
        [gCountedToday addObject:reelId];
        [d setInteger:[d integerForKey:kLimitCountKey] + 1 forKey:kLimitCountKey];
    }

    NSInteger minutes = [d integerForKey:kLimitSecondsKey] / 60;
    NSInteger every = IGTString(@"reelsBreakReminder").integerValue;
    if (every > 0 && minutes / every > [d integerForKey:kBreakShownKey]) {
        [d setInteger:minutes / every forKey:kBreakShownKey];
        dispatch_async(dispatch_get_main_queue(), ^{
            IGTInfoToast([NSString stringWithFormat:@"You've watched Reels for %ld minutes. Time for a break?", (long)minutes]);
        });
    }
    NSInteger countLimit = IGTString(@"reelsDailyLimit").integerValue, timeLimit = IGTString(@"reelsTimeLimit").integerValue;
    if (countLimit > 0 && [d integerForKey:kLimitCountKey] > countLimit + [d integerForKey:kLimitExtraKey]) return YES;
    return timeLimit > 0 && minutes >= timeLimit + [d integerForKey:kLimitExtraMinutesKey];
}

static void IGTShowLimitReached(void) {
    UIViewController *top = IGTTopViewController();
    if (gLimitAlertShowing || !top) return;
    gLimitAlertShowing = YES;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"Reels limit reached"
                         message:[NSString stringWithFormat:@"Today: %@. The count starts over at midnight.", IGTReelsUsageText()]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Keep going a bit" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSUserDefaults *d = IGTUsageDefaults();
        [d setInteger:[d integerForKey:kLimitExtraKey] + kExtra forKey:kLimitExtraKey];
        [d setInteger:[d integerForKey:kLimitSecondsKey] / 60 - IGTString(@"reelsTimeLimit").integerValue + kExtra forKey:kLimitExtraMinutesKey];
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

static void IGTReelShown(id media) {
    if (IGTCountReel(media)) dispatch_async(dispatch_get_main_queue(), ^{ IGTShowLimitReached(); });
}

#pragma mark - Action button

static void IGTSetSpeed(NSString *speed) {
    IGTSet(@"videoSpeed", speed);
    IGTToast(speed.floatValue == 1 ? @"Normal speed" : [NSString stringWithFormat:@"%@× speed", speed]);
}

static void IGTCopyCaption(id media) {
    id caption = IGTGet(media, @selector(caption));
    NSString *text = [caption isKindOfClass:NSString.class] ? caption : IGTSafeValue(caption, @"text");
    if (![text isKindOfClass:NSString.class] || !text.length) { IGTToast(@"This reel has no caption"); return; }
    UIPasteboard.generalPasteboard.string = text;
    IGTToast(@"Caption copied");
}

// Menu for a reel or long video; `view` is inside its cell, `repost` taps Instagram's own repost.
static UIMenu *IGTActionMenu(UIView *view, void (^repost)(void)) {
    __weak UIView *weakView = view;
    UIDeferredMenuElement *items = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
        id media = weakView ? IGTReelMedia(weakView) : nil;
        NSMutableArray *out = [NSMutableArray array];
        NSString *date = IGTFlag(@"reelDateInMenu") ? IGTReelDate(IGTMediaDate(media)) : nil;
        if (date) {
            UIAction *d = [UIAction actionWithTitle:[@"Posted " stringByAppendingString:date] image:[UIImage systemImageNamed:@"calendar"] identifier:nil handler:^(UIAction *a) {}];
            d.attributes = UIMenuElementAttributesDisabled;
            [out addObject:d];
        }
        [out addObject:[UIAction actionWithTitle:@"Download" image:[UIImage systemImageNamed:@"arrow.down.circle"] identifier:nil handler:^(UIAction *a) {
            if (media) IGTDownloadMedia(media); else IGTToast(@"Couldn't find this video");
        }]];
        [out addObject:[UIAction actionWithTitle:@"Repost" image:[UIImage systemImageNamed:@"arrow.2.squarepath"] identifier:nil handler:^(UIAction *a) { repost(); }]];
        [out addObject:[UIAction actionWithTitle:@"Copy Caption" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(UIAction *a) { IGTCopyCaption(media); }]];
        NSMutableArray *speeds = [NSMutableArray array];
        for (NSString *s in @[@"0.5", @"0.75", @"1", @"1.25", @"1.5", @"1.75", @"2"]) {
            UIAction *a = [UIAction actionWithTitle:(s.floatValue == 1 ? @"Normal" : [s stringByAppendingString:@"×"]) image:nil identifier:nil handler:^(UIAction *x) { IGTSetSpeed(s); }];
            if (s.floatValue == gVideoSpeed) a.state = UIMenuElementStateOn;
            [speeds addObject:a];
        }
        [out addObject:[UIMenu menuWithTitle:@"Speed" image:[UIImage systemImageNamed:@"speedometer"] identifier:nil options:0 children:speeds]];
        done(out);
    }];
    return [UIMenu menuWithTitle:@"" children:@[items]];
}

// Tap runs the Customize Menu choice; holding (or "Show Menu") opens the menu.
static UIButton *IGTActionButton(UIView *host, void (^repost)(void)) {
    __weak UIView *weakHost = host;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        NSString *tap = IGTString(@"reelActionTap");
        id media = weakHost ? IGTReelMedia(weakHost) : nil;
        if ([tap isEqualToString:@"download"]) { if (media) IGTDownloadMedia(media); else IGTToast(@"Couldn't find this video"); }
        else if ([tap isEqualToString:@"repost"]) repost();
        else if ([tap isEqualToString:@"caption"]) IGTCopyCaption(media);
    }]];
    [b setImage:[UIImage systemImageNamed:@"ellipsis.circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.accessibilityLabel = @"IGG actions";
    b.layer.shadowOpacity = 0.3;
    b.layer.shadowRadius = 2;
    b.layer.shadowOffset = CGSizeZero;
    b.frame = CGRectMake(0, 0, 40, 40);
    b.menu = IGTActionMenu(host, repost);
    return b;
}

static void IGTUpdateActionButton(UIView *ufi) {
    UIButton *b = objc_getAssociatedObject(ufi, &kActionButtonKey);
    b.hidden = !IGTFlag(@"reelActionButton") || ufi.hidden || ufi.alpha < 0.05;
    b.showsMenuAsPrimaryAction = [IGTString(@"reelActionTap") isEqualToString:@"menu"];
}

// Count labels under the reel buttons: digits with K/M/, separators.
static void IGTHideCounts(UIView *v) {
    static NSCharacterSet *notCount;
    if (!notCount) notCount = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789.,KkMmBb "] invertedSet];
    for (UIView *s in v.subviews) {
        if ([s isKindOfClass:UILabel.class]) {
            NSString *t = ((UILabel *)s).text;
            if (t.length && [t rangeOfCharacterFromSet:notCount].location == NSNotFound) s.hidden = YES;
        } else IGTHideCounts(s);
    }
}

%group ReelUFI
%hook IGSundialViewerVerticalUFI
- (void)setAlpha:(CGFloat)alpha { %orig; IGTUpdateActionButton((UIView *)self); }
- (void)setHidden:(BOOL)hidden { %orig; IGTUpdateActionButton((UIView *)self); }

- (void)configureWithMedia:(id)media interactionCountVisibilityHelper:(id)helper {
    %orig;
    IGTReelShown(media);
}

- (void)configureWithViewModel:(id)viewModel {
    %orig;
    IGTReelShown(IGTSafeValue(viewModel, @"mediaAccess"));
}

- (void)didTapRepostButton {
    if (!IGTFlag(@"confirmReelReposts")) { %orig; return; }
    IGTConfirm(@"Repost this reel?", @"Repost", ^{ %orig; });
}

- (void)layoutSubviews {
    %orig;
    UIView *ufi = (UIView *)self;
    // Only hide: Instagram hides some buttons itself (your own reels, ads) and must keep doing so.
    NSDictionary<NSString *, NSString *> *buttons = @{ @"reelHideLike": @"likeButton", @"reelHideComment": @"commentButton",
        @"reelHideRepost": @"repostButton", @"reelHideShare": @"sendButton", @"reelHideMore": @"moreOptionsButton",
        @"reelHideAudio": @"audioAttributionButton" };
    for (NSString *key in buttons) {
        if (!IGTFlag(key)) continue;
        UIView *b = IGTGet(ufi, NSSelectorFromString(buttons[key]));
        if ([b isKindOfClass:UIView.class]) b.hidden = YES;
    }
    if (IGTFlag(@"reelHideCounts")) IGTHideCounts(ufi);

    UIView *container = ufi.superview;
    if (!container) return;
    UIButton *b = objc_getAssociatedObject(ufi, &kActionButtonKey);
    if (!b) {
        __weak IGSundialViewerVerticalUFI *weakUFI = self;
        b = IGTActionButton(ufi, ^{ [weakUFI didTapRepostButton]; });
        objc_setAssociatedObject(ufi, &kActionButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (b.superview != container) [container addSubview:b];
    IGTUpdateActionButton(ufi);
    b.center = CGPointMake(CGRectGetMidX(ufi.frame), CGRectGetMinY(ufi.frame) - b.bounds.size.height / 2 - 4);
    [container bringSubviewToFront:b];
}
%end
%end

#pragma mark - Hold to pause

// Instagram plays at 2x while the edges are held; leave those to it.
static BOOL IGTIsEdgeHold(UIView *cell, id gesture) {
    if (![gesture isKindOfClass:UIGestureRecognizer.class]) return YES; // unknown: keep Instagram's behavior
    CGFloat x = [(UIGestureRecognizer *)gesture locationInView:cell].x, w = cell.bounds.size.width;
    return x < w * 0.2 || x > w * 0.8; // shortcut: Instagram's own edge width isn't exposed; 20% stays inside it
}

static void IGTSetPausedByHold(IGSundialViewerVideoCell *cell, BOOL paused) {
    // Reason 0 for both, so the pause Instagram records is the one lifted again.
    if (paused) [cell pauseWithReason:0]; else [cell playWithReason:0];
    [cell setControlOverlayAlpha:(paused ? 0 : 1) shouldUpdateVideoControls:YES shouldUpdateSubtitleOverlay:NO shouldUpdateGlow:NO];
}

%group HoldToPause
%hook IGSundialViewerVideoCell
- (void)gestureController:(id)controller didObserveLongPressBegin:(id)gesture {
    BOOL ours = IGTFlag(@"reelHoldToPause") && !IGTIsEdgeHold((UIView *)self, gesture);
    objc_setAssociatedObject(self, &kHoldStateKey, ours ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!ours) { %orig; return; }
    IGTSetPausedByHold(self, YES);
}
- (void)gestureController:(id)controller didObserveLongPressChange:(id)gesture {
    if (!objc_getAssociatedObject(self, &kHoldStateKey)) %orig;
}
- (void)gestureController:(id)controller didObserveLongPressEnd:(id)gesture {
    if (!objc_getAssociatedObject(self, &kHoldStateKey)) { %orig; return; }
    objc_setAssociatedObject(self, &kHoldStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IGTSetPausedByHold(self, NO);
}
%end
%end

%group ProgressBar
%hook IGSundialViewerVideoCell
- (void)setProgressIndicatorAlpha:(double)alpha {
    %orig(IGTFlag(@"reelAlwaysProgress") ? 1 : alpha);
}
%end
%end

#pragma mark - Password-locked reels

%group LockedReels
%hook IGMediaOverlayProfileWithPasswordView
- (void)layoutSubviews {
    %orig;
    UIView *view = (UIView *)self;
    UIButton *b = objc_getAssociatedObject(self, &kUnlockButtonKey);
    if (!IGTFlag(@"openLockedReels")) { b.hidden = YES; return; }
    if (!b) {
        __weak IGMediaOverlayProfileWithPasswordView *weakSelf = self;
        b = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            IGMediaOverlayProfileWithPasswordView *v = weakSelf;
            NSString *answer = IGTIvar(v, "_answer");
            UITextField *field = IGTIvar(v, "_passwordTextField");
            if (![answer isKindOfClass:NSString.class] || !answer.length || ![field isKindOfClass:UITextField.class]) {
                IGTToast(@"No code found for this reel");
                return;
            }
            field.text = answer; // the overlay carries the creator's code; submit it as if typed
            if ([v respondsToSelector:@selector(_didTapSubmitButton)]) [v _didTapSubmitButton];
        }]];
        [b setTitle:@"Open Without Code" forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        b.tintColor = UIColor.whiteColor;
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.2];
        b.layer.cornerRadius = 18;
        objc_setAssociatedObject(self, &kUnlockButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [view addSubview:b];
    }
    b.hidden = NO;
    [b sizeToFit];
    b.bounds = CGRectInset(b.bounds, -16, -4);
    b.center = CGPointMake(CGRectGetMidX(view.bounds), view.safeAreaInsets.top + 70);
    [view bringSubviewToFront:b];
}
%end
%end

#pragma mark - Repost dates

static id IGTMediaAround(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        id post = IGTIvar(v, "_post"); // feed post cells
        if (post) return post;
        if ([v isKindOfClass:UICollectionViewCell.class]) break;
    }
    return IGTReelMedia(view);
}

static NSString *IGTRepostSummary(id media) {
    id reposts = IGTGet(media, @selector(reposts));
    if (![reposts isKindOfClass:NSArray.class] || ![reposts count]) return nil;
    NSMutableArray *lines = [NSMutableArray array];
    for (id r in reposts) {
        id user = IGTGet(r, @selector(userFragment));
        NSString *name = IGTSafeValue(user, @"username") ?: @"Someone";
        NSString *when = IGTReelDate(IGTGet(r, @selector(createdAtDate)));
        NSString *expires = IGTReelDate(IGTGet(r, @selector(expiringAtDate)));
        NSMutableString *line = [NSMutableString stringWithFormat:@"%@ reposted %@", name, when ?: @""];
        if (expires) [line appendFormat:@" · note expires %@", expires];
        [lines addObject:line];
    }
    return [lines componentsJoinedByString:@"\n"];
}

%group RepostDate
%hook IGRepostView
- (void)didTapNote {
    %orig;
    if (!IGTFlag(@"showRepostDate")) return;
    NSString *text = IGTRepostSummary(IGTMediaAround((UIView *)self));
    if (text) IGTInfoToast(text);
    else IGTLog(@"repost date: no reposts on %@", [IGTMediaAround((UIView *)self) class]);
}
%end
%end

#pragma mark - Long videos

%group LongVideo
%hook IGLongformVideoUFIFooterView
- (void)layoutSubviews {
    %orig;
    UIView *bar = (UIView *)self;
    UIButton *b = objc_getAssociatedObject(self, &kActionButtonKey);
    if (!IGTFlag(@"longVideoActionButton")) { b.hidden = YES; return; }
    if (!b) {
        __weak IGLongformVideoUFIFooterView *weakBar = self;
        b = IGTActionButton(bar, ^{ [weakBar didTapRepost]; });
        objc_setAssociatedObject(self, &kActionButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bar addSubview:b];
    }
    b.hidden = NO;
    b.showsMenuAsPrimaryAction = [IGTString(@"reelActionTap") isEqualToString:@"menu"];
    CGFloat end = 0;
    for (UIView *s in bar.subviews) if (s != b && !s.hidden && s.alpha > 0.05) end = MAX(end, CGRectGetMaxX(s.frame));
    CGFloat w = b.bounds.size.width;
    b.center = CGPointMake(MIN(end + 4 + w / 2, bar.bounds.size.width - w / 2), CGRectGetMidY(bar.bounds));
}
%end
%end

#pragma mark - Auto-advance and speed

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
    if (gVideoSpeed != 1) [self setRate:1]; // play may start at 1x without going through setRate:; this applies the speed
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class playback = objc_getClass("_TtC30IGSundialCommonUIVideoPlayback26IGSundialVideoPlaybackView");
    if (IGTCanHook(playback, @selector(videoPlayerDidLoop:), @"reels auto-advance"))
        %init(AutoAdvance, IGSundialVideoPlaybackView = playback);

    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reel buttons")
        && IGTCanHook(reelUFI, @selector(configureWithViewModel:), @"reel buttons")
        && IGTCanHook(reelUFI, @selector(didTapRepostButton), @"reel buttons")
        && IGTCanHook(reelUFI, @selector(layoutSubviews), @"reel buttons")) {
        gCountedToday = [NSMutableSet set];
        %init(ReelUFI, IGSundialViewerVerticalUFI = reelUFI);
    }

    Class videoCell = objc_getClass("IGSundialViewerVideoCell");
    if (IGTCanHook(videoCell, @selector(gestureController:didObserveLongPressBegin:), @"hold to pause")
        && IGTCanHook(videoCell, @selector(gestureController:didObserveLongPressChange:), @"hold to pause")
        && IGTCanHook(videoCell, @selector(gestureController:didObserveLongPressEnd:), @"hold to pause")
        && IGTCanHook(videoCell, @selector(pauseWithReason:), @"hold to pause")
        && IGTCanHook(videoCell, @selector(playWithReason:), @"hold to pause")
        && IGTCanHook(videoCell, @selector(setControlOverlayAlpha:shouldUpdateVideoControls:shouldUpdateSubtitleOverlay:shouldUpdateGlow:), @"hold to pause"))
        %init(HoldToPause, IGSundialViewerVideoCell = videoCell);
    if (IGTCanHook(videoCell, @selector(setProgressIndicatorAlpha:), @"reel progress bar"))
        %init(ProgressBar, IGSundialViewerVideoCell = videoCell);

    if (IGTCanHook(objc_getClass("IGMediaOverlayProfileWithPasswordView"), @selector(layoutSubviews), @"password-locked reels"))
        %init(LockedReels);

    Class repostView = objc_getClass("_TtC11IGRepostsUI12IGRepostView");
    if (IGTCanHook(repostView, @selector(didTapNote), @"repost date")) %init(RepostDate, IGRepostView = repostView);

    Class footer = objc_getClass("_TtC22IGLongformVideoOverlay28IGLongformVideoUFIFooterView");
    if (IGTCanHook(footer, @selector(layoutSubviews), @"long video action button")
        && IGTCanHook(footer, @selector(didTapRepost), @"long video action button"))
        %init(LongVideo, IGLongformVideoUFIFooterView = footer);

    gVideoSpeed = IGTString(@"videoSpeed").floatValue ?: 1;
    [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        if ([n.object isEqual:@"videoSpeed"]) gVideoSpeed = IGTString(@"videoSpeed").floatValue ?: 1;
    }];
    if (IGTCanHook(AVPlayer.class, @selector(setRate:), @"video speed")
        && IGTCanHook(AVPlayer.class, @selector(play), @"video speed")) %init(Speed);
}
