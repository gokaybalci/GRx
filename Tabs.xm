// Hide tab bar buttons by their accessibility identifier (verified in 457.0.0),
// and long-press the Home tab to open IGG settings.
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

static NSDictionary<NSString *, NSString *> *IGTTabFlags(void) {
    return @{
        @"explore-tab": @"hideTabExplore",
        @"reels-tab": @"hideTabReels",
        @"camera-tab": @"hideTabCreate",
        @"direct-inbox-tab": @"hideTabInbox",
    };
}

%group TabBar
%hook IGTabBar
- (void)layoutSubviews {
    %orig;
    id buttons = [self respondsToSelector:@selector(buttons)] ? [(id<IGTMediaLike>)self buttons] : nil;
    if (![buttons isKindOfClass:NSArray.class]) return;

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
    if (!anyHidden || !visible.count) return;
    // shortcut: spreads the remaining buttons evenly over the bar; swiping between tabs can still reach a hidden one.
    CGFloat width = self.bounds.size.width / visible.count;
    [visible enumerateObjectsUsingBlock:^(UIView *b, NSUInteger i, BOOL *stop) {
        CGRect f = b.frame;
        b.frame = CGRectMake(i * width + (width - f.size.width) / 2, f.origin.y, f.size.width, f.size.height);
    }];
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGTabBar"), @selector(layoutSubviews), @"tab hiding")) %init(TabBar);
}
