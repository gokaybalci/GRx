// Hide tab bar buttons by their accessibility identifier (verified in 457.0.0),
// and long-press the Home tab to open GRx settings.
#import "IGT.h"

@interface IGTabBar : UIView @end

static char kHomeGestureKey;

static void IGTAddSettingsGesture(UIView *home) {
    if (objc_getAssociatedObject(home, &kHomeGestureKey)) return;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) { if (g.state == UIGestureRecognizerStateBegan) IGTOpenSettings(); };
    [home addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)]];
    objc_setAssociatedObject(home, &kHomeGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static __weak UIView *gTabBar; // redrawn when a tab bar setting changes
static char kPillKey, kBlurKey, kTintKey, kBgKey;

static BOOL IGTFloatingOn(void) { return ![IGTString(@"tabBarStyle") isEqualToString:@"classic"]; } // unset means the floating default

// Floating style: hide the bar's own background, show a tinted, blurred pill near the bottom edge.
static CGRect IGTApplyFloating(UIView *bar, NSArray<UIView *> *buttons) {
    UIView *pill = objc_getAssociatedObject(bar, &kPillKey);
    BOOL on = IGTFloatingOn();
    if (!on && !pill) return CGRectZero;
    if (!pill) {
        pill = [UIView new];
        pill.userInteractionEnabled = NO;
        pill.clipsToBounds = YES;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
        UIView *tint = [UIView new];
        for (UIView *v in @[blur, tint]) {
            v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [pill addSubview:v];
        }
        objc_setAssociatedObject(bar, &kPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kBlurKey, blur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kTintKey, tint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pill.hidden = !on;
    // Remember the bar's own background so switching back to Classic restores it.
    if (on && !objc_getAssociatedObject(bar, &kBgKey)) objc_setAssociatedObject(bar, &kBgKey, bar.backgroundColor ?: UIColor.clearColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    bar.backgroundColor = on ? UIColor.clearColor : objc_getAssociatedObject(bar, &kBgKey);
    for (UIView *v in bar.subviews)
        if (v != pill && ![buttons containsObject:v]) v.alpha = on ? 0 : 1; // background, top hairline
    if (!on || !buttons.count) return CGRectZero;

    CGFloat scale = IGTNumber(@"tabBarSize") ?: 1, blur = IGTNumber(@"tabBarBlur");
    ((UIView *)objc_getAssociatedObject(bar, &kBlurKey)).alpha = blur;
    UIView *tint = objc_getAssociatedObject(bar, &kTintKey);
    tint.backgroundColor = IGTColorFromHex(IGTString(@"tabBarColor")) ?: [UIColor colorWithWhite:0.11 alpha:1];
    tint.alpha = 0.35 + 0.5 * (1 - blur); // less blur → more color, so the pill stays visible

    CGFloat buttonHeight = 0;
    for (UIView *b in buttons) buttonHeight = MAX(buttonHeight, b.bounds.size.height);
    CGFloat height = (buttonHeight + 12) * scale;
    CGFloat inset = 16;
    // As low as it goes while keeping clear of the home indicator.
    CGFloat bottom = bar.bounds.size.height - MAX(bar.safeAreaInsets.bottom - 14, 6);
    CGRect frame = CGRectMake(inset, bottom - height, bar.bounds.size.width - 2 * inset, height);
    pill.frame = frame;
    pill.layer.cornerRadius = height / 2;
    if (pill.superview != bar) [bar insertSubview:pill atIndex:0];
    else [bar sendSubviewToBack:pill];
    return frame;
}

static NSDictionary<NSString *, NSString *> *IGTTabFlags(void) {
    static NSDictionary *flags;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ flags = @{
        @"explore-tab": @"hideTabExplore",
        @"reels-tab": @"hideTabReels",
        @"camera-tab": @"hideTabCreate",
        @"direct-inbox-tab": @"hideTabInbox",
    }; });
    return flags;
}

%group TabBar
%hook IGTabBar
- (void)layoutSubviews {
    id buttons = [self respondsToSelector:@selector(buttons)] ? [(id<IGTMediaLike>)self buttons] : nil;
    if (![buttons isKindOfClass:NSArray.class]) { %orig; return; }
    gTabBar = self;
    // Instagram lays buttons out by frame, which is undefined under a transform; clear our scale first.
    for (UIView *b in buttons) if ([b isKindOfClass:UIView.class]) b.transform = CGAffineTransformIdentity;
    %orig;

    NSMutableArray<UIView *> *visible = [NSMutableArray array];
    BOOL anyHidden = NO;
    for (UIView *b in buttons) {
        if (![b isKindOfClass:UIView.class]) continue;
        if ([b.accessibilityIdentifier isEqualToString:@"mainfeed-tab"]) IGTAddSettingsGesture(b);
        NSString *flag = IGTTabFlags()[b.accessibilityIdentifier ?: @""];
        b.hidden = flag && IGTFlag(flag);
        anyHidden |= b.hidden;
        if (!b.hidden) [visible addObject:b];
    }
    CGRect pill = IGTApplyFloating(self, visible);
    if ((!anyHidden && CGRectIsEmpty(pill)) || !visible.count) return;
    // shortcut: spreads the remaining buttons evenly over the bar (or the pill); swiping between tabs can still reach a hidden one.
    BOOL floating = !CGRectIsEmpty(pill);
    CGFloat left = floating ? CGRectGetMinX(pill) : 0;
    CGFloat width = (floating ? pill.size.width : self.bounds.size.width) / visible.count;
    CGFloat scale = floating ? (IGTNumber(@"tabBarSize") ?: 1) : 1;
    [visible enumerateObjectsUsingBlock:^(UIView *b, NSUInteger i, BOOL *stop) {
        b.center = CGPointMake(left + (i + 0.5) * width, floating ? CGRectGetMidY(pill) : b.center.y);
        b.transform = CGAffineTransformMakeScale(scale, scale);
    }];
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGTabBar"), @selector(layoutSubviews), @"tab hiding")) {
        %init(TabBar);
        [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *n) { if ([n.object hasPrefix:@"tabBar"]) [gTabBar setNeedsLayout]; }];
    }
}
