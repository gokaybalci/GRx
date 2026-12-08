// Comments, profiles and the Activity tab: copy comments, the profile action button and follow labels, hold to zoom
// profile photos, local profile spoofing, hide Threads notifications and button.
#import "IGT.h"

@interface IGProfileAvatarView : UIView @end
@interface IGActivityFeedViewController : UIViewController @end
@interface IGProfileNavigationHeaderView : UIView @end
@interface IGCommentCell : UIView @end
@interface IGFollowListCollectionCell : UICollectionViewCell
- (id)user;
@end
@interface IGBaseUser : NSObject @end
@interface IGProfileNavigationItemsController : NSObject
- (id)barcelonaButton;
@end
@interface IGProfileViewController : UIViewController
- (id)navigationBarController;
@end
@interface IGBadgedNavigationButton : UIView @end
@interface NSObject (GRxProfileNav)
- (id)navigationItemsController;
@end

static char kAvatarGestureKey, kCommentGestureKey;
static const NSInteger kProfileButtonTag = 0x16C3;

#pragma mark - GRx pill on your own profile

static const NSInteger kFollowLabelTag = 0x16C5, kActionButtonTag = 0x16C6, kListLabelTag = 0x16C7;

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

// Whether `user` follows you: Instagram's friendship status, else GRx's last follower check; nil if unknown.
static NSNumber *IGTFollowsYou(id user) {
    // 458 moved it into friendshipStatus (IGAPIRelationshipInfoDict.followedBy); older builds had it on the user.
    id follows = IGTSafeValue(IGTSafeValue(user, @"friendshipStatus"), @"followedBy") ?: IGTSafeValue(user, @"followsCurrentUser");
    if ([follows isKindOfClass:NSNumber.class]) return follows;
    return IGTTrackedFollower([IGTSafeValue(user, @"pk") description]);
}

// "Follows you" in green or "Doesn't follow you" in red, drawn in the Profile Label Style.
static void IGTStyleFollowLabel(UILabel *label, BOOL yes, CGFloat height) {
    UIColor *color = yes ? [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1] : [UIColor colorWithRed:1 green:0.23 blue:0.19 alpha:1];
    NSString *style = IGTString(@"followLabelStyle");
    label.text = yes ? @"Follows you" : @"Doesn't follow you";
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = height / 2;
    label.clipsToBounds = YES;
    label.textColor = [style isEqualToString:@"filled"] ? UIColor.whiteColor : color;
    label.backgroundColor = [style isEqualToString:@"filled"] ? color
        : [style isEqualToString:@"tinted"] ? [color colorWithAlphaComponent:0.15] : UIColor.clearColor;
    label.layer.borderColor = color.CGColor;
    label.layer.borderWidth = [style isEqualToString:@"outlined"] ? 1 : 0;
    CGSize size = [label sizeThatFits:CGSizeMake(200, height)];
    label.bounds = CGRectMake(0, 0, size.width + ([style isEqualToString:@"text"] ? 0 : height - 2), height);
}

// Hidden when neither Instagram nor GRx's follower check knows.
static void IGTLayoutFollowLabel(UIView *header, UIViewController *profile, CGPoint anchor) {
    UILabel *label = (UILabel *)[header viewWithTag:kFollowLabelTag];
    id user = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
    NSNumber *follows = IGTFollowsYou(user);
    if (!IGTFlag(@"followsYouLabel") || !follows) { label.hidden = YES; return; }
    if (!label) {
        label = [UILabel new];
        label.tag = kFollowLabelTag;
        label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        [header addSubview:label];
    }
    IGTStyleFollowLabel(label, follows.boolValue, 18);
    label.center = CGPointMake(anchor.x - 8 - label.bounds.size.width / 2, anchor.y);
    label.hidden = NO;
    [header bringSubviewToFront:label];
}

#pragma mark - Action button at the top of profiles

static NSString *IGTUserText(id user, NSString *key) {
    id v = IGTSafeValue(user, key);
    if ([v isKindOfClass:NSURL.class]) v = [v absoluteString];
    return [v isKindOfClass:NSString.class] && [v length] ? v : ([v isKindOfClass:NSNumber.class] ? [v description] : nil);
}

// The biggest profile picture Instagram knows about; `fallback` if there's no URL or the download fails.
static void IGTFetchProfilePicture(id user, UIImage *fallback, void (^done)(UIImage *image)) {
    NSString *url = IGTUserText(IGTSafeValue(user, @"hdProfilePicUrlInfo"), @"urlString") ?: IGTUserText(user, @"profilePicURLString");
    NSURL *u = url ? [NSURL URLWithString:url] : nil;
    if (!u) { done(fallback); return; }
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(image ?: fallback); });
    }] resume];
}

static void IGTCopy(NSString *text, NSString *what) {
    if (!text.length) { IGTToast([what stringByAppendingString:@" is empty"]); return; }
    UIPasteboard.generalPasteboard.string = text;
    IGTToast([what stringByAppendingString:@" copied"]);
}

static NSString *IGTProfileLink(id user) {
    NSString *name = IGTUserText(user, @"username");
    return name ? [@"https://www.instagram.com/" stringByAppendingString:name] : nil;
}

static void IGTShowProfileInfo(id user) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSArray<NSString *> *f in @[@[@"Username", @"username"], @[@"Name", @"fullName"], @[@"User ID", @"pk"],
                                     @[@"Posts", @"mediaCount"], @[@"Followers", @"followerCount"], @[@"Following", @"followingCount"],
                                     @[@"Category", @"category"], @[@"Pronouns", @"pronouns"], @[@"Link", @"externalURLString"]]) {
        id raw = IGTSafeValue(user, f[1]);
        NSString *v = [raw isKindOfClass:NSArray.class] ? [raw componentsJoinedByString:@", "] : IGTUserText(user, f[1]);
        if (v.length) [lines addObject:[NSString stringWithFormat:@"%@: %@", f[0], v]];
    }
    for (NSArray<NSString *> *f in @[@[@"Private", @"isPrivate"], @[@"Verified", @"isVerified"]]) {
        id v = IGTSafeValue(user, f[1]);
        if ([v isKindOfClass:NSNumber.class]) [lines addObject:[NSString stringWithFormat:@"%@: %@", f[0], [v boolValue] ? @"Yes" : @"No"]];
    }
    NSNumber *follows = IGTFollowsYou(user);
    if (follows) [lines addObject:follows.boolValue ? @"Follows you" : @"Doesn't follow you"];
    NSString *bio = IGTUserText(user, @"biography");
    NSString *text = [lines componentsJoinedByString:@"\n"];
    if (bio) text = [text stringByAppendingFormat:@"\n\n%@", bio];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Profile Info" message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Copy All" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { IGTCopy(text, @"Info"); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [IGTTopViewController() presentViewController:a animated:YES completion:nil];
}

// Runs one of the menu's actions on the profile `header` belongs to.
static void IGTProfileAction(UIView *header, NSString *action) {
    UIViewController *profile = header ? IGTProfileController(header) : nil;
    id user = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
    if (!user) { IGTToast(@"Profile not loaded yet"); return; }
    if ([action isEqualToString:@"picture"] || [action isEqualToString:@"savePicture"]) {
        BOOL save = [action isEqualToString:@"savePicture"];
        IGTFetchProfilePicture(user, nil, ^(UIImage *image) {
            if (!image) { IGTToast(@"Couldn't load the profile picture"); return; }
            if (!save) { IGTShowImage(image); return; }
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil);
            IGTToast(@"Saved to Photos");
        });
    } else if ([action isEqualToString:@"info"]) IGTShowProfileInfo(user);
    else if ([action isEqualToString:@"username"]) IGTCopy(IGTUserText(user, @"username"), @"Username");
    else if ([action isEqualToString:@"name"]) IGTCopy(IGTUserText(user, @"fullName"), @"Name");
    else if ([action isEqualToString:@"bio"]) IGTCopy(IGTUserText(user, @"biography"), @"Bio");
    else if ([action isEqualToString:@"id"]) IGTCopy(IGTUserText(user, @"pk"), @"User ID");
    else if ([action isEqualToString:@"link"]) IGTCopy(IGTProfileLink(user), @"Link");
    else if ([action isEqualToString:@"share"]) {
        NSString *link = IGTProfileLink(user);
        UIViewController *top = IGTTopViewController();
        if (!link || !top) return;
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL URLWithString:link]] applicationActivities:nil];
        share.popoverPresentationController.sourceView = header;
        [top presentViewController:share animated:YES completion:nil];
    }
}

static UIMenu *IGTProfileMenu(UIView *header) {
    __weak UIView *weakHeader = header;
    UIAction *(^item)(NSString *, NSString *, NSString *) = ^(NSString *title, NSString *icon, NSString *action) {
        return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:icon] identifier:nil
                                 handler:^(UIAction *a) { IGTProfileAction(weakHeader, action); }];
    };
    UIMenu *copy = [UIMenu menuWithTitle:@"Copy" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil options:0 children:@[
        item(@"Username", @"at", @"username"), item(@"Name", @"person", @"name"), item(@"Bio", @"text.alignleft", @"bio"),
        item(@"User ID", @"number", @"id"), item(@"Profile Link", @"link", @"link"),
    ]];
    return [UIMenu menuWithTitle:@"" children:@[
        item(@"Profile Info", @"info.circle", @"info"),
        item(@"View Profile Picture", @"person.crop.circle", @"picture"),
        item(@"Save Profile Picture", @"square.and.arrow.down", @"savePicture"),
        copy,
        item(@"Share Profile", @"square.and.arrow.up", @"share"),
    ]];
}

// Placed at `anchor` (right to left); returns the new anchor left of it, or `anchor` when it's off.
static CGPoint IGTLayoutActionButton(UIView *header, CGPoint anchor) {
    UIButton *button = (UIButton *)[header viewWithTag:kActionButtonTag];
    if (!IGTFlag(@"profileActionButton")) { button.hidden = YES; return anchor; }
    if (!button) {
        __weak UIView *weakHeader = header;
        button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            IGTProfileAction(weakHeader, IGTString(@"profileActionTap"));
        }]];
        button.tag = kActionButtonTag;
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
        [button setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:config] forState:UIControlStateNormal];
        button.tintColor = UIColor.labelColor; // like Instagram's header icons in light and dark mode
        button.accessibilityLabel = @"GRx profile actions";
        button.menu = IGTProfileMenu(header);
        button.frame = CGRectMake(0, 0, 36, 36);
        [header addSubview:button];
    }
    // "Show Menu" opens the menu on tap; any other choice runs that action, and a long-press still opens the menu.
    button.showsMenuAsPrimaryAction = [IGTString(@"profileActionTap") isEqualToString:@"menu"];
    button.hidden = NO;
    button.center = CGPointMake(anchor.x - 4 - 18, anchor.y);
    [header bringSubviewToFront:button];
    return CGPointMake(button.frame.origin.x, anchor.y);
}

// The view showing the profile's full name (right of the avatar), or nil.
static UIView *IGTFullNameLabel(UIViewController *profile) {
    id user = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
    // Compared trimmed and in one Unicode form: "ö" can arrive as one character or as "o" plus a combining mark.
    NSString *(^clean)(NSString *) = ^(NSString *t) {
        return [t.precomposedStringWithCanonicalMapping stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    };
    NSString *name = clean(IGTUserText(user, @"fullName"));
    if (!name.length || !profile.isViewLoaded) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:profile.view];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v.hidden) continue;
        if (v.tag == kFollowLabelTag) continue;
        // A UILabel, or one of Instagram's own text views (a leaf that draws its text itself).
        NSString *text = [v isKindOfClass:UILabel.class] ? ((UILabel *)v).text : nil;
        if (!text && !v.subviews.count) {
            id attributed = [v respondsToSelector:@selector(attributedText)] ? [(id)v attributedText] : nil;
            text = [attributed isKindOfClass:NSAttributedString.class] ? [attributed string] : v.accessibilityLabel;
        }
        if ([clean(text) isEqualToString:name]) return v;
        [queue addObjectsFromArray:v.subviews];
    }
    return nil;
}

// Someone else's profile: follow label and action button on the full-name line, where there's room. Instagram's
// header buttons leave none next to a long username. NO when there's no full-name line to use.
static BOOL IGTLayoutNameLine(UIViewController *profile) {
    UIView *name = IGTFullNameLabel(profile);
    UIView *line = name.superview;
    if (!line) return NO;
    CGFloat textWidth = MIN([name sizeThatFits:CGSizeMake(CGFLOAT_MAX, name.bounds.size.height)].width, name.bounds.size.width);
    CGFloat x = CGRectGetMinX(name.frame) + textWidth + 8, midY = CGRectGetMidY(name.frame);
    IGTLayoutFollowLabel(line, profile, CGPointZero);
    IGTLayoutActionButton(line, CGPointZero);
    UIView *label = [line viewWithTag:kFollowLabelTag], *action = [line viewWithTag:kActionButtonTag];
    if (label && !label.hidden) { label.center = CGPointMake(x + label.bounds.size.width / 2, midY); x += label.bounds.size.width + 2; }
    if (action && !action.hidden) action.center = CGPointMake(x + 18, midY);
    return YES;
}

// GRx's buttons sit in the header next to Instagram's title. A wide title (long username, a wider app font) is scaled
// down so it ends before them instead of running underneath. The transform is reset before Instagram lays out again.
static void IGTFitTitle(UIView *header) {
    UIView *title = [header respondsToSelector:@selector(titleView)] ? [(id)header titleView] : nil;
    if (!title || title.hidden || title.superview == nil) return;
    CGFloat limit = CGFLOAT_MAX;
    for (NSNumber *tag in @[@(kProfileButtonTag), @(kFollowLabelTag), @(kActionButtonTag)]) {
        UIView *v = [header viewWithTag:tag.integerValue];
        if (v && !v.hidden && v.superview == header) limit = MIN(limit, CGRectGetMinX(v.frame) - 6);
    }
    if (limit == CGFLOAT_MAX) return;
    // What the title draws: its visible leaf views, leaving out full-width backgrounds.
    CGRect content = CGRectNull;
    NSMutableArray<UIView *> *queue = [title.subviews mutableCopy];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v.hidden || v.alpha < 0.05) continue;
        if (v.subviews.count && ![v isKindOfClass:UILabel.class]) { [queue addObjectsFromArray:v.subviews]; continue; }
        CGRect f = [v convertRect:v.bounds toView:header];
        if (f.size.width > 0 && f.size.width < title.bounds.size.width - 1) content = CGRectUnion(content, f);
    }
    if (CGRectIsNull(content) || CGRectGetMaxX(content) <= limit || content.size.width < 1) return;
    CGFloat s = MAX(0.6, (limit - content.origin.x) / content.size.width);
    CGFloat cx = CGRectGetMidX(title.frame);
    title.transform = CGAffineTransformMake(s, 0, 0, s, (content.origin.x - cx) * (1 - s), 0); // keeps the left edge in place
}

// Your own profile (root of the Profile tab): settings pill, and remember your account id for the tracker.
// Anyone else's profile: the follow label and action button on the full-name line (in the header if there's none).
static void IGTLayoutProfilePill(UIView *header) {
    UIViewController *profile = IGTProfileController(header);
    UIButton *pill = (UIButton *)[header viewWithTag:kProfileButtonTag];
    UIView *label = [header viewWithTag:kFollowLabelTag], *action = [header viewWithTag:kActionButtonTag];
    if (!profile) { pill.hidden = YES; label.hidden = YES; action.hidden = YES; return; }
    if (profile.navigationController.viewControllers.firstObject != profile) {
        pill.hidden = YES;
        if (IGTLayoutNameLine(profile)) { label.hidden = YES; action.hidden = YES; return; }
        CGPoint anchor = IGTTrailingAnchor(header, @[(id)pill ?: (id)NSNull.null, (id)label ?: (id)NSNull.null, (id)action ?: (id)NSNull.null]);
        IGTLayoutFollowLabel(header, profile, IGTLayoutActionButton(header, anchor));
        return;
    }
    CGPoint anchor = IGTTrailingAnchor(header, @[(id)pill ?: (id)NSNull.null, (id)label ?: (id)NSNull.null, (id)action ?: (id)NSNull.null]);
    anchor = IGTLayoutActionButton(header, anchor);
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
    UIView *title = [self respondsToSelector:@selector(titleView)] ? [(id)self titleView] : nil;
    title.transform = CGAffineTransformIdentity; // Instagram lays the title out unscaled; IGTFitTitle scales it again
    %orig;
    IGTLayoutProfilePill((UIView *)self);
    IGTFitTitle((UIView *)self);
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
    // 458: the Threads link sits in the story's args model, which has no ObjC getters; its description has it
    NSString *desc = [o description].lowercaseString;
    for (NSString *mark in @[@"barcelona://", @"barcelona_", @"threads.net", @"threads.com", @"text_post_app"])
        if ([desc containsString:mark]) return YES;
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

// 458: -barcelonaButton builds a new button on each call; the one on screen is in these strong Swift
// ivars (no type encoding, so IGTIvar can't read them).
static id IGTSwiftIvar(id obj, const char *name) {
    Ivar iv = obj ? class_getInstanceVariable(object_getClass(obj), name) : NULL;
    return iv ? (__bridge id)*(void **)((uint8_t *)(__bridge void *)obj + ivar_getOffset(iv)) : nil;
}

static char kThreadsButtonKey;

static void IGTMarkThreadsButton(id nav) {
    UIView *view = IGTSwiftIvar(nav, "barcelonaButtonView");
    if (![view isKindOfClass:UIView.class]) return;
    objc_setAssociatedObject(view, &kThreadsButtonKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.hidden = YES;
    [view setNeedsLayout];
}

%group ThreadsButton
%hook IGProfileNavigationItemsController
- (id)barcelonaButton {
    id button = %orig;
    if (IGTFlag(@"hideThreadsButton")) IGTMarkThreadsButton(self);
    return button;
}

- (NSArray *)generateBarButtonItems:(id)items placement:(NSInteger)placement {
    NSArray *result = %orig;
    if (!IGTFlag(@"hideThreadsButton") || ![result isKindOfClass:NSArray.class]) return result;
    id threads = IGTSwiftIvar(self, "barcelonaButtonItem");
    if (!threads) return result;
    return [result filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *b) {
        return item != threads && !([item isKindOfClass:UIBarButtonItem.class] && [item customView] == threads);
    }]];
}
%end

// What Sparkle (458) matches: the button, or a view inside it, is "profile-app-switch-button" / "Switch to Threads".
static BOOL IGTIsThreadsSwitch(UIView *view) {
    if (!view) return NO;
    if ([view.accessibilityIdentifier isEqualToString:@"profile-app-switch-button"]
        || [view.accessibilityLabel rangeOfString:@"switch to threads" options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    for (UIView *sub in view.subviews) if (IGTIsThreadsSwitch(sub)) return YES;
    return NO;
}

// The bar's own views; the button can be there without being one of the item's custom views.
static void IGTHideThreadsSwitchIn(UIView *view) {
    for (UIView *sub in view.subviews) {
        if ([sub.accessibilityIdentifier isEqualToString:@"profile-app-switch-button"]
            || [sub.accessibilityLabel rangeOfString:@"switch to threads" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            sub.hidden = YES;
            sub.alpha = 0;
        } else IGTHideThreadsSwitchIn(sub);
    }
}

// 458 builds the bar items in Swift, which skips the hook above; hide the button view on every layout instead.
static void IGTHideThreadsOnProfile(IGProfileViewController *self) {
    if (!IGTFlag(@"hideThreadsButton")) return;
    id nav = [[self navigationBarController] navigationItemsController];
    UIBarButtonItem *item = IGTSwiftIvar(nav, "barcelonaButtonItem");
    if ([item isKindOfClass:UIBarButtonItem.class]) {
        if (@available(iOS 16.0, *)) item.hidden = YES; // also drops the iOS 26 glass bubble around it
        item.customView.hidden = YES;
    }
    IGTMarkThreadsButton(nav);
    // Like Sparkle (built for 458): Instagram can rebuild the bar with a fresh Threads item (e.g. coming back
    // from the background), so also take it out of the bar itself.
    UINavigationItem *bar = [(UIViewController *)self navigationItem];
    NSArray *items = bar.rightBarButtonItems;
    NSIndexSet *threads = [items indexesOfObjectsPassingTest:^BOOL(UIBarButtonItem *it, NSUInteger i, BOOL *stop) {
        if (it == item || (it.customView && objc_getAssociatedObject(it.customView, &kThreadsButtonKey)) || IGTIsThreadsSwitch(it.customView)) return YES;
        NSString *tag = [[NSString stringWithFormat:@"%@ %@ %@", it.accessibilityIdentifier, it.accessibilityLabel,
                          it.customView.accessibilityIdentifier] lowercaseString];
        return [tag containsString:@"threads"] || [tag containsString:@"barcelona"];
    }];
    if (threads.count) {
        NSMutableArray *kept = [items mutableCopy];
        [kept removeObjectsAtIndexes:threads];
        bar.rightBarButtonItems = kept;
    }
    IGTHideThreadsSwitchIn([(UIViewController *)self navigationController].navigationBar);
    // Sparkle also walks the profile's own view: 458 draws the switch in the profile header, not the navigation bar.
    IGTHideThreadsSwitchIn(self.view);
}

%hook IGProfileViewController
- (void)viewDidLayoutSubviews {
    %orig;
    IGTHideThreadsOnProfile(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    IGTHideThreadsOnProfile(self); // Sparkle hooks this too: coming back from the background rebuilds the bar
}
%end

// Like RyukGram: Swift can show the button again, so its own layout keeps it hidden and zero-width (no gap).
%hook IGBadgedNavigationButton
- (void)layoutSubviews {
    %orig;
    if (!IGTFlag(@"hideThreadsButton") || !objc_getAssociatedObject(self, &kThreadsButtonKey)) return;
    UIView *view = (UIView *)self;
    view.hidden = YES;
    if (view.frame.size.width > 0) view.frame = (CGRect){view.frame.origin, {0, view.frame.size.height}};
}
%end
%end

#pragma mark - Hold to zoom the profile photo

%group Avatar
%hook IGProfileAvatarView
- (void)layoutSubviews {
    %orig;
    if (objc_getAssociatedObject(self, &kAvatarGestureKey)) return;
    __weak UIView *weakAvatar = self;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) {
        if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"profilePhotoZoom") || !weakAvatar) return;
        id pic = IGTIvar(weakAvatar, "_profilePic");
        id image = [pic respondsToSelector:@selector(image)] ? [(UIImageView *)pic image] : nil;
        UIImage *shown = [image isKindOfClass:UIImage.class] ? image : nil;
        UIViewController *profile = IGTProfileController(weakAvatar);
        id user = [profile respondsToSelector:@selector(user)] ? [profile performSelector:@selector(user)] : nil;
        if (!user) { IGTShowImage(shown); return; }
        IGTFetchProfilePicture(user, shown, ^(UIImage *hd) { IGTShowImage(hd); }); // full size instead of the small avatar
    };
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    hold.minimumPressDuration = 0.35; // before Instagram's own long-press (0.5 s)
    [self addGestureRecognizer:hold];
    objc_setAssociatedObject(self, &kAvatarGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

#pragma mark - Follow label in followers & following lists

%group FollowList
%hook IGFollowListCollectionCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UILabel *label = (UILabel *)[cell.contentView viewWithTag:kListLabelTag];
    UIView *button = IGTIvar(self, "_followButton");
    NSNumber *follows = IGTFlag(@"followsYouLabelLists") && [button isKindOfClass:UIView.class] && !button.hidden
        ? IGTFollowsYou([self user]) : nil;
    // In your own lists only "Doesn't follow you" is news; that also skips your followers list, where everyone follows you.
    UIResponder *r = cell;
    while (r && ![r isKindOfClass:objc_getClass("IGFollowListViewController")]) r = r.nextResponder;
    NSString *context = [IGTIvar(r, "_contextPK") description];
    if (follows.boolValue && context.length && [context isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"]])
        follows = nil;
    if (!follows) { label.hidden = YES; return; }
    if (!label) {
        label = [UILabel new];
        label.tag = kListLabelTag;
        label.font = [UIFont systemFontOfSize:9 weight:UIFontWeightBold];
        [cell.contentView addSubview:label];
    }
    IGTStyleFollowLabel(label, follows.boolValue, 13);
    CGRect f = [button convertRect:button.bounds toView:cell.contentView];
    label.center = CGPointMake(CGRectGetMidX(f), MIN(CGRectGetMaxY(f) + 3 + 6.5, cell.contentView.bounds.size.height - 6.5));
    label.hidden = NO;
}
%end
%end

#pragma mark - Profile spoofing (your own profile, this device only)

static BOOL gSpoofOn;

// The spoofed value for `key` when `user` is you, else nil.
static NSString *IGTSpoofed(id user, NSString *key) {
    if (!gSpoofOn) return nil;
    NSString *value = IGTString(key);
    if (!value.length) return nil;
    NSString *me = [NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"];
    return me.length && [[IGTSafeValue(user, @"pk") description] isEqualToString:me] ? value : nil;
}

static NSNumber *IGTSpoofedCount(id user, NSString *key) {
    NSString *v = IGTSpoofed(user, key);
    return v ? @(v.longLongValue) : nil;
}

%group Spoof
%hook IGBaseUser
- (id)fullName { return IGTSpoofed(self, @"spoofName") ?: %orig; }
- (id)followerCount { return IGTSpoofedCount(self, @"spoofFollowers") ?: %orig; }
- (id)followingCount { return IGTSpoofedCount(self, @"spoofFollowing") ?: %orig; }
- (id)mediaCount { return IGTSpoofedCount(self, @"spoofPosts") ?: %orig; }
- (id)isVerified { return IGTSpoofed(self, @"spoofVerified") ? @YES : %orig; }
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGActivityFeedViewController"), @selector(objectsForListAdapter:), @"Threads notifications"))
        %init(Activity);
    Class profileNav = objc_getClass("_TtC19IGProfileNavigation34IGProfileNavigationItemsController");
    Class badged = objc_getClass("_TtC19IGProfileNavigation24IGBadgedNavigationButton");
    if (IGTCanHook(profileNav, @selector(generateBarButtonItems:placement:), @"Threads button")
        && IGTCanHook(profileNav, @selector(barcelonaButton), @"Threads button")
        && IGTCanHook(objc_getClass("IGProfileViewController"), @selector(viewDidLayoutSubviews), @"Threads button")
        && IGTCanHook(objc_getClass("IGProfileViewController"), @selector(viewDidAppear:), @"Threads button")
        && IGTCanHook(badged, @selector(layoutSubviews), @"Threads button"))
        %init(ThreadsButton, IGProfileNavigationItemsController = profileNav, IGBadgedNavigationButton = badged);
    Class header = objc_getClass("_TtC24IGProfileNavigationSwift29IGProfileNavigationHeaderView");
    if (IGTCanHook(header, @selector(layoutSubviews), @"profile GRx pill"))
        %init(ProfilePill, IGProfileNavigationHeaderView = header);
    Class comment = objc_getClass("_TtC14IGCommentCells13IGCommentCell");
    if (IGTCanHook(comment, @selector(layoutSubviews), @"copy comments"))
        %init(CopyComments, IGCommentCell = comment);
    if (IGTCanHook(objc_getClass("IGProfileAvatarView"), @selector(layoutSubviews), @"profile photo zoom"))
        %init(Avatar);
    Class followCell = objc_getClass("IGFollowListCollectionCell");
    if (IGTCanHook(followCell, @selector(layoutSubviews), @"follow label in lists") && [followCell instancesRespondToSelector:@selector(user)])
        %init(FollowList);
    Class user = objc_getClass("IGBaseUser");
    if (IGTCanHook(user, @selector(fullName), @"profile spoofing") && IGTCanHook(user, @selector(followerCount), @"profile spoofing")
        && IGTCanHook(user, @selector(followingCount), @"profile spoofing") && IGTCanHook(user, @selector(mediaCount), @"profile spoofing")
        && IGTCanHook(user, @selector(isVerified), @"profile spoofing")) {
        %init(Spoof);
        gSpoofOn = IGTFlag(@"profileSpoof");
        [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            gSpoofOn = IGTFlag(@"profileSpoof");
        }];
    }
}
