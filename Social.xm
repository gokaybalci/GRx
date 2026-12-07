// Comments, profiles and the Activity tab: copy comments, zoom profile photos, hide Threads notifications.
#import "IGT.h"

@interface IGProfileAvatarView : UIView @end
@interface IGActivityFeedViewController : UIViewController @end

static char kAvatarGestureKey, kCommentGestureKey;

#pragma mark - Copy comments (long-press)

static void (*gCommentSuperDidMoveToWindow)(id, SEL);

// Added to IGCommentGroupTextCell only (it doesn't implement didMoveToWindow itself).
static void IGTCommentDidMoveToWindow(UIView *self, SEL _cmd) {
    gCommentSuperDidMoveToWindow(self, _cmd);
    if (!self.window || objc_getAssociatedObject(self, &kCommentGestureKey)) return;
    __weak UIView *weakCell = self;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) {
        if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"copyComments") || !weakCell) return;
        NSString *text = IGTLongestText(weakCell);
        if (!text.length) return;
        UIPasteboard.generalPasteboard.string = text;
        IGTToast(@"Comment copied");
    };
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    press.cancelsTouchesInView = NO;
    [self addGestureRecognizer:press];
    objc_setAssociatedObject(self, &kCommentGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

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
    if (IGTCanHook(objc_getClass("IGProfileAvatarView"), @selector(layoutSubviews), @"profile photo zoom"))
        %init(Avatar);

    Class comment = objc_getClass("IGCommentGroupTextCell");
    SEL sel = @selector(didMoveToWindow);
    if (comment && class_getSuperclass(comment)) {
        gCommentSuperDidMoveToWindow = (void (*)(id, SEL))class_getMethodImplementation(class_getSuperclass(comment), sel);
        if (!class_addMethod(comment, sel, (IMP)IGTCommentDidMoveToWindow, "v@:"))
            IGTLog(@"skipping copy comments: the cell now implements didMoveToWindow itself");
    } else {
        IGTLog(@"skipping copy comments hook: not in this Instagram version");
    }
}
