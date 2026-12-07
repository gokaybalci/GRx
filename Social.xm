// Comments, profiles and the Activity tab: copy comments, zoom profile photos, hide Threads notifications.
#import "IGT.h"

@interface IGProfileAvatarView : UIView @end
@interface IGActivityFeedViewController : UIViewController @end
@interface IGProfileNavigationHeaderView : UIView @end
@interface IGCommentCell : UIView @end

static char kAvatarGestureKey, kCommentGestureKey;
static const NSInteger kProfileButtonTag = 0x16C3;

#pragma mark - IGG pill on your own profile

// Your own profile is the root of the Profile tab; other people's profiles are pushed on top.
static BOOL IGTIsOwnProfileView(UIView *view) {
    UIResponder *r = view;
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    UIViewController *vc = (UIViewController *)r;
    while (vc && ![vc isKindOfClass:objc_getClass("IGProfileViewController")]) vc = vc.parentViewController;
    return vc && vc.navigationController.viewControllers.firstObject == vc;
}

// Place the pill just left of Instagram's own trailing header buttons, vertically centered on them.
static void IGTLayoutProfilePill(UIView *header) {
    UIButton *pill = (UIButton *)[header viewWithTag:kProfileButtonTag];
    if (!IGTIsOwnProfileView(header)) { pill.hidden = YES; return; }
    if (!pill) {
        pill = IGTPillButton(@"IGG settings", ^{ IGTOpenSettings(); });
        pill.tag = kProfileButtonTag;
        [header addSubview:pill];
    }
    CGFloat minX = header.bounds.size.width, midY = 0;
    NSMutableArray<UIView *> *queue = [header.subviews mutableCopy];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v == pill || v.hidden || v.alpha < 0.05) continue;
        CGRect f = [v convertRect:v.bounds toView:header];
        if ([v isKindOfClass:UIControl.class] && CGRectGetMidX(f) > header.bounds.size.width / 2
            && f.size.width < 70 && f.size.height < 70 && f.size.width > 10) {
            if (f.origin.x < minX) { minX = f.origin.x; midY = CGRectGetMidY(f); }
            continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    if (midY == 0) { minX = header.bounds.size.width - 8; midY = header.bounds.size.height / 2; } // no buttons found
    pill.hidden = NO;
    pill.center = CGPointMake(minX - 8 - pill.bounds.size.width / 2, midY);
    [header bringSubviewToFront:pill];
}

%group ProfilePill
%hook IGProfileNavigationHeaderView
- (void)layoutSubviews {
    %orig;
    IGTLayoutProfilePill((UIView *)self);
}
%end
%end

#pragma mark - Copy comments (long-press)

%group CopyComments
%hook IGCommentCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (objc_getAssociatedObject(cell, &kCommentGestureKey)) return;
    __weak UIView *weakCell = cell;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) {
        if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"copyComments") || !weakCell) return;
        NSString *text = IGTLongestText(weakCell);
        if (!text.length) return;
        UIPasteboard.generalPasteboard.string = text;
        IGTToast(@"Comment copied");
    };
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    press.minimumPressDuration = 0.35; // fires before Instagram's own long-press (0.5 s), which then doesn't start
    [cell addGestureRecognizer:press];
    objc_setAssociatedObject(cell, &kCommentGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

#pragma mark - Threads notifications

static NSString *IGTStringValue(id o, NSString *key) {
    @try {
        id v = [o valueForKey:key];
        if ([v isKindOfClass:NSString.class]) return v;
        if ([v isKindOfClass:NSURL.class]) return [v absoluteString];
        return [v respondsToSelector:@selector(absoluteString)] ? [v absoluteString] : nil;
    } @catch (NSException *e) {
        return nil; // key not on this model in this Instagram version
    }
}

// Threads is "Barcelona" (BCN) inside Meta's code; notification names look like "barcelona_activity".
static BOOL IGTIsThreadsItem(id o) {
    NSString *cls = NSStringFromClass([o class]);
    if ([cls hasPrefix:@"BCN"] || [cls rangeOfString:@"Threads"].location != NSNotFound
        || [cls rangeOfString:@"Barcelona"].location != NSNotFound) return YES;
    for (NSString *key in @[@"notificationName", @"destination"]) {
        NSString *v = IGTStringValue(o, key).lowercaseString;
        if ([v containsString:@"barcelona"] || [v containsString:@"threads"]) return YES;
    }
    return NO;
}

%group Activity
%hook IGActivityFeedViewController
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTFlag(@"hideThreadsNotifications") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTIsThreadsItem(o);
    }]];
}
%end
%end

#pragma mark - Profile photo zoom (double-tap)

%group Avatar
%hook IGProfileAvatarView
- (void)layoutSubviews {
    %orig;
    if (objc_getAssociatedObject(self, &kAvatarGestureKey)) return;
    __weak UIView *weakAvatar = self;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UITapGestureRecognizer *g) {
        if (!IGTFlag(@"profilePhotoZoom") || !weakAvatar) return;
        id pic = IGTIvar(weakAvatar, "_profilePic");
        id image = [pic respondsToSelector:@selector(image)] ? [(UIImageView *)pic image] : nil;
        IGTShowImage([image isKindOfClass:UIImage.class] ? image : nil);
    };
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    doubleTap.numberOfTapsRequired = 2;
    [self addGestureRecognizer:doubleTap];
    objc_setAssociatedObject(self, &kAvatarGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

%ctor {
    if (IGTCanHook(objc_getClass("IGActivityFeedViewController"), @selector(objectsForListAdapter:), @"Threads notifications"))
        %init(Activity);
    Class header = objc_getClass("_TtC24IGProfileNavigationSwift29IGProfileNavigationHeaderView");
    if (IGTCanHook(header, @selector(layoutSubviews), @"profile IGG pill"))
        %init(ProfilePill, IGProfileNavigationHeaderView = header);
    Class comment = objc_getClass("_TtC14IGCommentCells13IGCommentCell");
    if (IGTCanHook(comment, @selector(layoutSubviews), @"copy comments"))
        %init(CopyComments, IGCommentCell = comment);
    if (IGTCanHook(objc_getClass("IGProfileAvatarView"), @selector(layoutSubviews), @"profile photo zoom"))
        %init(Avatar);
}
