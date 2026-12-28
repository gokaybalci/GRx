// Reels: action button, hold to pause, reel buttons, speed, password-locked reels, repost dates, limits.
#import "IGT.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>

@interface IGSundialViewerVerticalUFI : UIView
- (void)didTapRepostButton;
@end
@interface IGSundialViewerVideoCell : UIView
- (void)pauseWithReason:(NSInteger)reason;
- (void)playWithReason:(NSInteger)reason;
- (BOOL)isPlaying;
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

#pragma mark - Limits and usage

static NSString *const kLimitDayKey = @"grx.reelsLimit.day";
static NSString *const kLimitCountKey = @"grx.reelsLimit.count";
static NSString *const kLimitExtraKey = @"grx.reelsLimit.extra";
static NSString *const kLimitSecondsKey = @"grx.reelsLimit.seconds";
static NSString *const kLimitExtraMinutesKey = @"grx.reelsLimit.extraMinutes";
static NSString *const kBreakShownKey = @"grx.reelsLimit.breaksShown";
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
    id pk = IGTObjGetter(media, @selector(igapiPk)) ?: IGTObjGetter(media, @selector(pk));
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
    id caption = IGTObjGetter(media, @selector(caption));
    NSString *text = [caption isKindOfClass:NSString.class] ? caption : IGTSafeValue(caption, @"text");
    if (![text isKindOfClass:NSString.class] || !text.length) { IGTToast(@"This reel has no caption"); return; }
    UIPasteboard.generalPasteboard.string = text;
    IGTToast(@"Caption copied");
}

// Held menu with the optional extras (Settings › Reels); nil when both are off.
static UIMenu *IGTExtrasMenu(UIView *view) {
    if (!IGTFlag(@"reelCopyCaption") && !IGTFlag(@"reelSpeedMenu")) return nil;
    __weak UIView *weakView = view;
    UIDeferredMenuElement *items = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
        NSMutableArray *out = [NSMutableArray array];
        if (IGTFlag(@"reelCopyCaption"))
            [out addObject:[UIAction actionWithTitle:@"Copy Caption" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(UIAction *a) {
                IGTCopyCaption(weakView ? IGTReelMedia(weakView) : nil);
            }]];
        if (IGTFlag(@"reelSpeedMenu")) {
            NSMutableArray *speeds = [NSMutableArray array];
            for (NSString *s in @[@"0.5", @"0.75", @"1", @"1.25", @"1.5", @"1.75", @"2"]) {
                UIAction *a = [UIAction actionWithTitle:(s.floatValue == 1 ? @"Normal" : [s stringByAppendingString:@"×"]) image:nil identifier:nil handler:^(UIAction *x) { IGTSetSpeed(s); }];
                if (s.floatValue == gVideoSpeed) a.state = UIMenuElementStateOn;
                [speeds addObject:a];
            }
            [out addObject:[UIMenu menuWithTitle:@"Speed" image:[UIImage systemImageNamed:@"speedometer"] identifier:nil options:0 children:speeds]];
        }
        done(out);
    }];
    return [UIMenu menuWithTitle:@"" children:@[items]];
}

// The download pill; tap downloads. Callers set its held menu (IGTExtrasMenu) on each layout.
static UIButton *IGTActionButton(UIView *host) {
    __weak UIView *weakHost = host;
    UIButton *b = IGTPillButton(@"Download", ^{
        id media = weakHost ? IGTReelMedia(weakHost) : nil;
        if (media) IGTDownloadMedia(media); else IGTToast(@"Couldn't find this video");
    });
    return b;
}

static void IGTUpdateActionButton(UIView *ufi) {
    UIButton *b = objc_getAssociatedObject(ufi, &kActionButtonKey);
    b.hidden = !IGTFlag(@"reelActionButton") || ufi.hidden || ufi.alpha < 0.05;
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
- (void)setFrame:(CGRect)frame { %orig; IGTPlacePillAboveUFI((UIView *)self, objc_getAssociatedObject(self, &kActionButtonKey), 4); }
- (void)setCenter:(CGPoint)center { %orig; IGTPlacePillAboveUFI((UIView *)self, objc_getAssociatedObject(self, &kActionButtonKey), 4); }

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
        UIView *b = IGTObjGetter(ufi, NSSelectorFromString(buttons[key]));
        if ([b isKindOfClass:UIView.class]) b.hidden = YES;
    }
    if (IGTFlag(@"reelHideCounts")) IGTHideCounts(ufi);

    UIView *container = ufi.superview;
    if (!container) return;
    UIButton *b = objc_getAssociatedObject(ufi, &kActionButtonKey);
    if (!b) {
        b = IGTActionButton(ufi);
        objc_setAssociatedObject(ufi, &kActionButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (b.superview != container) [container addSubview:b];
    IGTUpdateActionButton(ufi);
    b.menu = IGTExtrasMenu(ufi);
    IGTPlacePillAboveUFI(ufi, b, 4);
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

static void IGTSetPausedByHold(IGSundialViewerVideoCell *cell, BOOL paused, BOOL wasPlaying) {
    // Reason 0 for both, so the pause Instagram records is the one lifted again.
    // A reel the user had already tap-paused stays paused after the hold.
    if (paused) [cell pauseWithReason:0]; else if (wasPlaying) [cell playWithReason:0];
    [cell setControlOverlayAlpha:(paused ? 0 : 1) shouldUpdateVideoControls:YES shouldUpdateSubtitleOverlay:NO shouldUpdateGlow:NO];
}

%group HoldToPause
%hook IGSundialViewerVideoCell
- (void)gestureController:(id)controller didObserveLongPressBegin:(id)gesture {
    BOOL ours = IGTFlag(@"reelHoldToPause") && !IGTIsEdgeHold((UIView *)self, gesture);
    // Holds whether the reel was playing when the hold began, so release only resumes what the hold paused.
    objc_setAssociatedObject(self, &kHoldStateKey, ours ? @([self isPlaying]) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!ours) { %orig; return; }
    IGTSetPausedByHold(self, YES, NO);
}
- (void)gestureController:(id)controller didObserveLongPressChange:(id)gesture {
    if (!objc_getAssociatedObject(self, &kHoldStateKey)) %orig;
}
- (void)gestureController:(id)controller didObserveLongPressEnd:(id)gesture {
    NSNumber *wasPlaying = objc_getAssociatedObject(self, &kHoldStateKey);
    if (!wasPlaying) { %orig; return; }
    objc_setAssociatedObject(self, &kHoldStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IGTSetPausedByHold(self, NO, wasPlaying.boolValue);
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
    id reposts = IGTObjGetter(media, @selector(reposts));
    if (![reposts isKindOfClass:NSArray.class] || ![reposts count]) return nil;
    NSMutableArray *lines = [NSMutableArray array];
    for (id r in reposts) {
        id user = IGTObjGetter(r, @selector(userFragment));
        NSString *name = IGTSafeValue(user, @"username") ?: @"Someone";
        NSString *when = IGTReelDate(IGTObjGetter(r, @selector(createdAtDate)));
        NSString *expires = IGTReelDate(IGTObjGetter(r, @selector(expiringAtDate)));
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
        b = IGTActionButton(bar);
        objc_setAssociatedObject(self, &kActionButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bar addSubview:b];
    }
    b.hidden = NO;
    b.menu = IGTExtrasMenu(bar);
    CGFloat end = 0;
    for (UIView *s in bar.subviews) if (s != b && !s.hidden && s.alpha > 0.05) end = MAX(end, CGRectGetMaxX(s.frame));
    CGFloat w = b.bounds.size.width;
    b.center = CGPointMake(MIN(end + 4 + w / 2, bar.bounds.size.width - w / 2), CGRectGetMidY(bar.bounds));
}
%end
%end

#pragma mark - Auto-advance and speed

// Regram's auto-advance: the playback callback's first field is a play count that rises each time the reel ends and loops.
typedef struct { NSInteger plays; double time; double duration; } IGTPlaybackState; // {?=qdd}

@interface IGSundialFeedViewController : UIViewController
- (void)scrollToNextItemAnimated:(BOOL)animated;
@end
// Gets the reels playback callback: the feed controller up to 458, a Swift event handler from 460.
@interface IGTSundialPlaybackEvents : NSObject @end

static char kWatchedMediaKey, kArmedPlaysKey, kLastTimeKey;
static CFTimeInterval gLastAdvance;

static NSString *IGTMediaId(id media) {
    id m = IGTObjGetter(media, @selector(mediaId));
    return [m isKindOfClass:NSString.class] ? m : nil;
}

// The reels feed: the callback's own receiver up to 458; from 460 the IGListKit view controller of the reel's
// section controller (IGListSectionController.viewController), or one of its parents.
static IGSundialFeedViewController *IGTSundialFeed(id receiver, id sc) {
    Class feedClass = objc_getClass("IGSundialFeedViewController");
    if ([receiver isKindOfClass:feedClass]) return receiver;
    for (id vc = IGTObjGetter(sc, @selector(viewController)); [vc isKindOfClass:UIViewController.class]; vc = [vc parentViewController])
        if ([vc isKindOfClass:feedClass]) return vc;
    static BOOL logged;
    if (!logged) { logged = YES; IGTLog(@"reels auto-advance: no feed controller from %@", [sc class]); }
    return nil;
}

%group AutoAdvance
%hook IGTSundialPlaybackEvents
- (void)sundialViewerVideoSectionController:(id)sc didUpdatePlaybackState:(IGTPlaybackState)state {
    %orig;
    if (!IGTFlag(@"reelsAutoAdvance")) return;
    IGSundialFeedViewController *feed = IGTSundialFeed(self, sc);
    if (!feed) return;
    // Only the reel on screen counts; 458 renamed currentPlaybackMedia, and Regram treats "unknown" as current.
    NSString *mediaId = IGTMediaId(IGTObjGetter(sc, @selector(video)));
    NSString *current = IGTMediaId(IGTObjGetter(feed, @selector(currentPlaybackMedia)) ?: IGTObjGetter(feed, @selector(currentPlaybackMediaAccess)));
    double lastTime = [objc_getAssociatedObject(feed, &kLastTimeKey) doubleValue];
    objc_setAssociatedObject(feed, &kLastTimeKey, @(state.time), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (mediaId && current && ![mediaId isEqualToString:current]) return;

    BOOL fresh = !mediaId || ![objc_getAssociatedObject(feed, &kWatchedMediaKey) isEqualToString:mediaId];
    if (fresh) {
        objc_setAssociatedObject(feed, &kWatchedMediaKey, mediaId, OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(feed, &kArmedPlaysKey, @-1, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSInteger armed = [objc_getAssociatedObject(feed, &kArmedPlaysKey) integerValue];
    if (armed < 0) {
        // Arm near the start of the reel, or when the time jumped back (a loop); remember the play count then.
        if (state.time > 2 && (fresh || state.time >= lastTime)) return;
        objc_setAssociatedObject(feed, &kArmedPlaysKey, @(state.plays), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (state.plays <= armed || feed.presentedViewController) return;
    objc_setAssociatedObject(feed, &kArmedPlaysKey, @(state.plays), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gLastAdvance < 0.5) return; // never skip two reels at once
    gLastAdvance = now;
    [feed scrollToNextItemAnimated:YES];
}
%end
%end

%group Speed
%hook AVPlayer
// The system player has its own speed menu; multiplying it would play faster than the menu says.
- (void)setRate:(float)rate {
    %orig(rate > 0 && !IGTIsSystemPlayer(self) ? rate * gVideoSpeed : rate);
}
- (void)play {
    %orig;
    // play may start at 1x without going through setRate:; this applies the speed
    if (gVideoSpeed != 1 && !IGTIsSystemPlayer(self)) [self setRate:1];
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class sundial = objc_getClass("IGSundialFeedViewController");
    Class playback = objc_getClass("_TtC43IGSundialFeedContextSectionControllerEvents37IGSundialFeedOrganicVideoEventHandler") ?: sundial;
    if (IGTCanHook(playback, @selector(sundialViewerVideoSectionController:didUpdatePlaybackState:), @"reels auto-advance")
        && IGTCanHook(sundial, @selector(scrollToNextItemAnimated:), @"reels auto-advance"))
        %init(AutoAdvance, IGTSundialPlaybackEvents = playback);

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
