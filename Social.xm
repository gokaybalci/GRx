// Comments, profiles and the Activity tab: copy comments, zoom profile photos, hide Threads notifications and button.
#import "IGT.h"

@interface IGProfileAvatarView : UIView @end
@interface IGActivityFeedViewController : UIViewController @end
@interface IGProfileNavigationHeaderView : UIView @end
@interface IGCommentCell : UIView @end
@interface IGProfileNavigationItemsController : NSObject
- (id)barcelonaButton;
@end

static char kAvatarGestureKey, kCommentGestureKey;
static const NSInteger kProfileButtonTag = 0x16C3;

#pragma mark - GRx pill on your own profile

static const NSInteger kFollowLabelTag = 0x16C5;

static UIViewController *IGTProfileController(UIView *view) {
    UIResponder *r = view;
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    UIViewController *vc = (UIViewController *)r;
    while (vc && ![vc isKindOfClass:objc_getClass("IGProfileViewController")]) vc = vc.parentViewController;
    return vc;
}

// Left edge and vertical center of Instagram's trailing header buttons (or the right edge if none).
static CGPoint IGTTrailingAnchor(UIView *header, NSArray<UIView *> *skip) {
    CGFloat minX = header.bounds.size.width, midY = 0;
    NSMutableArray<UIView *> *queue = [header.subviews mutableCopy];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([skip containsObject:v] || v.hidden || v.alpha < 0.05) continue;
        CGRect f = [v convertRect:v.bounds toView:header];
        if ([v isKindOfClass:UIControl.class] && CGRectGetMidX(f) > header.bounds.size.width / 2
            && f.size.width < 70 && f.size.height < 70 && f.size.width > 10) {
            if (f.origin.x < minX) { minX = f.origin.x; midY = CGRectGetMidY(f); }
            continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    if (midY == 0) { minX = header.bounds.size.width - 8; midY = header.bounds.size.height / 2; } // no buttons found
    return CGPointMake(minX, midY);
}

// "Follows you" in green or "Doesn't follow you" in red; hidden when Instagram hasn't said.
static void IGTLayoutFollowLabel(UIView *header, UIViewController *profile, CGPoint anchor) {
    UILabel *label = (UILabel *)[header viewWithTag:kFollowLabelTag];
    id user = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
    // 458 moved it into friendshipStatus (IGAPIRelationshipInfoDict.followedBy); older builds had it on the user.
    id follows = IGTSafeValue(IGTSafeValue(user, @"friendshipStatus"), @"followedBy") ?: IGTSafeValue(user, @"followsCurrentUser");
    if (!IGTFlag(@"followsYouLabel") || ![follows isKindOfClass:NSNumber.class]) { label.hidden = YES; return; }
    if (!label) {
        label = [UILabel new];
        label.tag = kFollowLabelTag;
        label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        label.textAlignment = NSTextAlignmentCenter;
        label.layer.cornerRadius = 9;
        label.clipsToBounds = YES;
        [header addSubview:label];
    }
    BOOL yes = [follows boolValue];
    UIColor *color = yes ? [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1] : [UIColor colorWithRed:1 green:0.23 blue:0.19 alpha:1];
    label.text = yes ? @"Follows you" : @"Doesn't follow you";
    label.textColor = color;
    label.backgroundColor = [color colorWithAlphaComponent:0.15];
    CGSize size = [label sizeThatFits:CGSizeMake(200, 20)];
    label.bounds = CGRectMake(0, 0, size.width + 16, 18);
    label.center = CGPointMake(anchor.x - 8 - label.bounds.size.width / 2, anchor.y);
    label.hidden = NO;
    [header bringSubviewToFront:label];
}

// Your own profile (root of the Profile tab): settings pill, and remember your account id for the tracker.
// Anyone else's profile: the follow label in the same spot.
static void IGTLayoutProfilePill(UIView *header) {
    UIViewController *profile = IGTProfileController(header);
    UIButton *pill = (UIButton *)[header viewWithTag:kProfileButtonTag];
    UIView *label = [header viewWithTag:kFollowLabelTag];
    if (!profile) { pill.hidden = YES; label.hidden = YES; return; }
    CGPoint anchor = IGTTrailingAnchor(header, @[(id)pill ?: (id)NSNull.null, (id)label ?: (id)NSNull.null]);
    if (profile.navigationController.viewControllers.firstObject != profile) {
        pill.hidden = YES;
        IGTLayoutFollowLabel(header, profile, anchor);
        return;
    }
    label.hidden = YES;
    id me = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
    NSString *myPK = [IGTSafeValue(me, @"pk") description];
    if (myPK.length && ![myPK isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"]])
        [NSUserDefaults.standardUserDefaults setObject:myPK forKey:@"grx.myPK"];
    if (!pill) {
        pill = IGTPillButton(@"GRx settings", ^{ IGTOpenSettings(); });
        pill.tag = kProfileButtonTag;
        pill.tintColor = UIColor.labelColor; // match Instagram's header icons in light and dark mode
        pill.layer.shadowOpacity = 0;
        [header addSubview:pill];
    }
    pill.hidden = NO;
    pill.center = CGPointMake(anchor.x - 8 - pill.bounds.size.width / 2, anchor.y);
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
    if (![objects isKindOfClass:NSArray.class]) return objects;
    if (IGTFlag(@"debugLogging")) { // shortcut: Threads items aren't matched in 458 yet; this shows what they look like
        static NSMutableSet *logged;
        if (!logged) logged = [NSMutableSet set];
        for (id o in objects) {
            NSString *kind = [NSString stringWithFormat:@"%@ %@", [o class], IGTStringValue(o, @"notificationName")];
            if ([logged containsObject:kind]) continue;
            [logged addObject:kind];
            NSString *desc = [o description];
            IGTLog(@"activity item: %@ | %@", kind, desc.length > 400 ? [desc substringToIndex:400] : desc);
        }
    }
    if (!IGTFlag(@"hideThreadsNotifications")) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTIsThreadsItem(o);
    }]];
}
%end
%end

#pragma mark - Threads button in the profile top bar

%group ThreadsButton
%hook IGProfileNavigationItemsController
- (NSArray *)generateBarButtonItems:(id)items placement:(NSInteger)placement {
    NSArray *result = %orig;
    if (!IGTFlag(@"hideThreadsButton") || ![result isKindOfClass:NSArray.class]) return result;
    id threads = [self barcelonaButton];
    if (!threads) return result;
    return [result filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *b) {
        return item != threads && !([item isKindOfClass:UIBarButtonItem.class] && [item customView] == threads);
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
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGActivityFeedViewController"), @selector(objectsForListAdapter:), @"Threads notifications"))
        %init(Activity);
    Class profileNav = objc_getClass("_TtC19IGProfileNavigation34IGProfileNavigationItemsController");
    if (IGTCanHook(profileNav, @selector(generateBarButtonItems:placement:), @"Threads button")
        && IGTCanHook(profileNav, @selector(barcelonaButton), @"Threads button"))
        %init(ThreadsButton, IGProfileNavigationItemsController = profileNav);
    Class header = objc_getClass("_TtC24IGProfileNavigationSwift29IGProfileNavigationHeaderView");
    if (IGTCanHook(header, @selector(layoutSubviews), @"profile GRx pill"))
        %init(ProfilePill, IGProfileNavigationHeaderView = header);
    Class comment = objc_getClass("_TtC14IGCommentCells13IGCommentCell");
    if (IGTCanHook(comment, @selector(layoutSubviews), @"copy comments"))
        %init(CopyComments, IGCommentCell = comment);
    if (IGTCanHook(objc_getClass("IGProfileAvatarView"), @selector(layoutSubviews), @"profile photo zoom"))
        %init(Avatar);
}
