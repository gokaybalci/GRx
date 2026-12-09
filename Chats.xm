// Messages page: keep unsent messages (with alerts and a log), ask before refreshing the inbox,
// Quick Controls (a per-chat panel from the + menu or a floating button), hold a note to copy it,
// and turning off swipe-up into disappearing messages.
#import "IGT.h"

@interface IGDirectThreadViewController : UIViewController
- (id)threadId;
@end
@interface IGDirectInboxViewController : UIViewController @end
@interface IGDirectNotesTrayUserCell : UIView
- (UIView *)userNoteView;
@end
@interface IGDSMenuItem : NSObject
- (instancetype)initWithTitle:(NSString *)title image:(UIImage *)image handler:(void (^)(void))handler;
- (NSString *)title;
@end

#pragma mark - Unsent messages

static NSString *const kUnsentLogKey = @"grx.unsentLog"; // not a setting: newest-first array of dictionaries
static NSCache *gRecentMessages;      // message id → Instagram's message dictionary, for text in alerts and the log
static NSMutableSet *gMyUnsends;      // server ids of messages you unsent in this session
static NSMutableSet *gNotedUnsends;   // ids already alerted/logged (several matchers see the same delta)

static NSString *IGTMessageSummary(NSDictionary *m) {
    NSString *text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : nil;
    if (text.length) return text;
    NSString *type = [m[@"item_type"] isKindOfClass:NSString.class] ? m[@"item_type"] : nil;
    return type.length ? [NSString stringWithFormat:@"(%@)", [type stringByReplacingOccurrencesOfString:@"_" withString:@" "]] : @"(a message)";
}

static BOOL IGTIsMine(NSString *messageId, NSDictionary *m) {
    if ([gMyUnsends containsObject:messageId]) return YES;
    NSString *me = [NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"];
    return me.length && [[m[@"user_id"] description] isEqualToString:me];
}

static void IGTNoteUnsent(NSString *messageId, NSDictionary *m) {
    if ([gNotedUnsends containsObject:messageId]) return;
    if (gNotedUnsends.count > 2000) [gNotedUnsends removeAllObjects]; // grows per unsend; a reset only risks one repeat alert
    [gNotedUnsends addObject:messageId];
    NSString *summary = IGTMessageSummary(m);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (IGTFlag(@"alertUnsent")) IGTToast([NSString stringWithFormat:@"Unsent: %@", summary]);
        if (!IGTFlag(@"unsentLog")) return;
        NSMutableDictionary *entry = [@{ @"id": messageId, @"text": summary, @"date": NSDate.date } mutableCopy];
        if (m[@"user_id"]) entry[@"user"] = [m[@"user_id"] description];
        NSArray *old = [NSUserDefaults.standardUserDefaults arrayForKey:kUnsentLogKey] ?: @[];
        NSArray *log = [@[entry] arrayByAddingObjectsFromArray:old];
        if (log.count > 300) log = [log subarrayWithRange:NSMakeRange(0, 300)];
        [NSUserDefaults.standardUserDefaults setObject:log forKey:kUnsentLogKey];
    });
}

// Remembers new messages and decides whether a "remove item" delta (an unsend) is dropped.
static BOOL IGTDropRemoval(id delta) {
    NSString *added = IGTIvar(delta, "_addItem_messageId");
    NSDictionary *dict = IGTIvar(delta, "_addItem_messageDictionary");
    if ([added isKindOfClass:NSString.class] && [dict isKindOfClass:NSDictionary.class]) [gRecentMessages setObject:dict forKey:added];
    NSString *removed = IGTIvar(delta, "_removeItem_messageId");
    if (![removed isKindOfClass:NSString.class]) return NO;
    NSDictionary *m = [gRecentMessages objectForKey:removed];
    BOOL mine = IGTIsMine(removed, m);
    if (!mine) IGTNoteUnsent(removed, m);
    if (!IGTFlag(@"keepUnsent")) return NO;
    return !mine || IGTFlag(@"keepMineToo");
}

static NSArray<NSDictionary *> *IGTUnsentLogPage(void) {
    NSArray *log = [NSUserDefaults.standardUserDefaults arrayForKey:kUnsentLogKey];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateStyle = NSDateFormatterShortStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *e in log) {
        NSString *text = e[@"text"];
        NSString *when = [e[@"date"] isKindOfClass:NSDate.class] ? [f stringFromDate:e[@"date"]] : @"";
        [rows addObject:@{ @"title": text ?: @"", @"subtitle": e[@"user"] ? [NSString stringWithFormat:@"%@ · from user %@", when, e[@"user"]] : when,
                           @"action": [^(UINavigationController *nav) { UIPasteboard.generalPasteboard.string = text; IGTToast(@"Copied"); } copy] }];
    }
    return @[
        @{ @"footer": rows.count ? @"Tap a message to copy it. Only messages that arrived while Instagram was open show their text."
                                 : @"No unsent messages yet. Turn on Keep a Log to collect them.", @"items": rows },
        @{ @"items": @[ @{ @"title": @"Clear Log", @"action": [^(UINavigationController *nav) {
            IGTConfirm(@"Clear the unsent messages log?", @"Clear", ^{
                [NSUserDefaults.standardUserDefaults removeObjectForKey:kUnsentLogKey];
                [nav popViewControllerAnimated:YES];
            });
        } copy] } ] },
    ];
}

void IGTOpenUnsentLog(UINavigationController *nav) {
    [nav pushViewController:IGTPageViewController(@"Unsent Messages", ^{ return IGTUnsentLogPage(); }) animated:YES];
}

%group Unsent
%hook IGDirectRealtimeIrisThreadDelta
- (BOOL)matchBooleanAddItem:(id)add removeItem:(BOOL (^)(id))remove replaceItem:(id)replace mutateItem:(id)mutate
       mutateThreadMetadata:(id)meta markSeen:(id)seen replaceThreadMetadata:(id)replaceMeta removeThread:(id)removeThread
markSeenDisappearingMessages:(id)seenDisappearing refetchItem:(id)refetch {
    if (IGTDropRemoval(self)) remove = ^BOOL(id messageId) { return NO; };
    return %orig(add, remove, replace, mutate, meta, seen, replaceMeta, removeThread, seenDisappearing, refetch);
}
%end

%hook IGDirectRealtimeIrisThreadDeltaMatcher
+ (id)match:(id)delta addItem:(id)add removeItem:(id (^)(id))remove replaceItem:(id)replace mutateItem:(id)mutate
mutateThreadMetadata:(id)meta markSeen:(id)seen replaceThreadMetadata:(id)replaceMeta removeThread:(id)removeThread
markSeenDisappearingMessages:(id)seenDisappearing refetchItem:(id)refetch {
    if (IGTDropRemoval(delta)) remove = ^id(id messageId) { return nil; };
    return %orig(delta, add, remove, replace, mutate, meta, seen, replaceMeta, removeThread, seenDisappearing, refetch);
}
%end

// Your own unsends: remember their ids so Keep Mine Too can tell them apart.
%hook IGDirectMessageOutgoingUpdateRemoveMessagesMutationProcessor
- (id)initWithDirectRepo:(id)repo networker:(id)networker threadId:(id)threadId messageKeys:(NSArray *)keys reason:(NSInteger)reason dataProvider:(id)provider {
    if ([keys isKindOfClass:NSArray.class])
        for (id key in keys) {
            NSString *serverId = IGTIvar(key, "_messageServerId");
            if ([serverId isKindOfClass:NSString.class]) { if (gMyUnsends.count > 2000) [gMyUnsends removeAllObjects]; [gMyUnsends addObject:serverId]; }
        }
    return %orig;
}
%end
%end

#pragma mark - Ask before refreshing the inbox

static UIView *IGTFindRefreshControl(UIView *root) {
    if ([root respondsToSelector:@selector(finishLoading)] && [NSStringFromClass(root.class) containsString:@"RefreshControl"]) return root;
    for (UIView *v in root.subviews) {
        UIView *found = IGTFindRefreshControl(v);
        if (found) return found;
    }
    return nil;
}

%group InboxRefresh
%hook IGDirectInboxViewController
- (void)refreshDidStart {
    if (!IGTFlag(@"keepUnsent") || !IGTFlag(@"askBeforeInboxRefresh")) { %orig; return; }
    UIViewController *vc = (UIViewController *)self;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Refresh your chats?"
        message:@"Refreshing removes the unsent messages GRx kept." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [IGTFindRefreshControl(vc.view) performSelector:@selector(finishLoading)];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Refresh" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { %orig; }]];
    [vc presentViewController:alert animated:YES completion:nil];
}
%end
%end

#pragma mark - Quick Controls

static __weak IGDirectThreadViewController *gOpenThread; // the chat on screen
static BOOL gBuildingPlusMenu;
static const NSInteger kQuickButtonTag = 0x16D1;

static NSString *IGTThreadId(IGDirectThreadViewController *vc) {
    id t = [vc respondsToSelector:@selector(threadId)] ? [vc threadId] : nil;
    return [t isKindOfClass:NSString.class] ? t : [t description];
}

static NSString *IGTChatKey(NSString *feature, NSString *threadId) { return [NSString stringWithFormat:@"%@.%@", feature, threadId]; }

static void IGTOpenQuickControls(IGDirectThreadViewController *chat) {
    NSString *threadId = IGTThreadId(chat);
    if (!threadId.length) { IGTToast(@"Couldn't read this chat"); return; }
    NSString *name = chat.navigationItem.title.length ? chat.navigationItem.title : chat.title;
    UIViewController *panel = IGTPageViewController(name.length ? name : @"Quick Controls", ^NSArray *{
        return @[
            @{ @"title": @"In This Chat", @"footer": @"Only for this chat. Your settings in GRx › Privacy still apply everywhere.", @"items": @[
                @{ @"key": IGTChatKey(@"chatHideTyping", threadId), @"title": @"Hide That I'm Typing", @"default": @NO },
            ] },
            @{ @"title": @"Saved", @"items": @[
                @{ @"title": @"Unsent Messages", @"icon": @"trash.slash", @"action": [^(UINavigationController *nav) { IGTOpenUnsentLog(nav); } copy] },
            ] },
        ];
    });
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:panel];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    panel.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose primaryAction:
        [UIAction actionWithHandler:^(UIAction *a) { [nav dismissViewControllerAnimated:YES completion:nil]; }]];
    [IGTTopViewController() presentViewController:nav animated:YES completion:nil];
}

static void IGTLayoutQuickButton(IGDirectThreadViewController *vc) {
    UIButton *button = (UIButton *)[vc.view viewWithTag:kQuickButtonTag];
    if (!IGTFlag(@"quickControlsButton")) { [button removeFromSuperview]; return; }
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = kQuickButtonTag;
        button.frame = CGRectMake(0, 0, 44, 44);
        button.layer.cornerRadius = 22;
        button.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.85];
        button.tintColor = UIColor.whiteColor;
        button.accessibilityLabel = @"Quick Controls";
        [button setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
        __weak IGDirectThreadViewController *weakVC = vc;
        [button addAction:[UIAction actionWithHandler:^(UIAction *a) { if (weakVC) IGTOpenQuickControls(weakVC); }]
         forControlEvents:UIControlEventTouchUpInside];
        IGTBlockTarget *drag = [IGTBlockTarget new];
        drag.block = ^(UIPanGestureRecognizer *pan) {
            UIView *b = pan.view, *host = b.superview;
            CGPoint t = [pan translationInView:host];
            CGRect safe = UIEdgeInsetsInsetRect(host.bounds, host.safeAreaInsets);
            b.center = CGPointMake(MIN(MAX(b.center.x + t.x, CGRectGetMinX(safe) + 22), CGRectGetMaxX(safe) - 22),
                                   MIN(MAX(b.center.y + t.y, CGRectGetMinY(safe) + 22), CGRectGetMaxY(safe) - 22));
            [pan setTranslation:CGPointZero inView:host];
            if (pan.state == UIGestureRecognizerStateEnded) // saved as a fraction of the screen so rotation keeps it on screen
                [NSUserDefaults.standardUserDefaults setObject:@[@(b.center.x / host.bounds.size.width), @(b.center.y / host.bounds.size.height)]
                                                        forKey:@"grx.quickButtonPosition"];
        };
        [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:drag action:@selector(fire:)]];
        objc_setAssociatedObject(button, &kQuickButtonTag, drag, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [vc.view addSubview:button];
        NSArray *pos = [NSUserDefaults.standardUserDefaults arrayForKey:@"grx.quickButtonPosition"];
        CGSize size = vc.view.bounds.size;
        button.center = pos.count == 2 ? CGPointMake([pos[0] doubleValue] * size.width, [pos[1] doubleValue] * size.height)
                                       : CGPointMake(size.width - 38, size.height * 0.3);
    }
    [vc.view bringSubviewToFront:button];
}

%group QuickControls
%hook IGDirectThreadViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gOpenThread = self;
    IGTLayoutQuickButton(self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (gOpenThread == self) gOpenThread = nil;
}
%end

// The + menu next to the message field is an IGDSMenu built while one of these runs.
%hook IGDirectComposer
- (void)presentOverflowButtonMenuWithSender:(id)sender {
    gBuildingPlusMenu = YES;
    %orig;
    gBuildingPlusMenu = NO;
}
%end
%hook IGDirectComposerOverflowController
- (void)presentMenuItemGroupWithSender:(id)sender {
    gBuildingPlusMenu = YES;
    %orig;
    gBuildingPlusMenu = NO;
}
%end
%end

static NSArray *IGTWithQuickControls(NSArray *items) {
    Class itemClass = objc_getClass("IGDSMenuItem");
    IGDirectThreadViewController *chat = gOpenThread;
    if (!gBuildingPlusMenu || !chat || !IGTFlag(@"quickControlsPlusMenu") || ![items isKindOfClass:NSArray.class]
        || ![itemClass instancesRespondToSelector:@selector(initWithTitle:image:handler:)]) return items;
    for (id item in items)
        if ([item respondsToSelector:@selector(title)] && [[item title] isEqual:@"Quick Controls"]) return items; // inits call each other
    __weak IGDirectThreadViewController *weakChat = chat;
    IGDSMenuItem *quick = [[itemClass alloc] initWithTitle:@"Quick Controls" image:[UIImage systemImageNamed:@"slider.horizontal.3"] handler:^{
        // Let the menu finish closing before presenting over the chat.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakChat) IGTOpenQuickControls(weakChat);
        });
    }];
    return quick ? [items arrayByAddingObject:quick] : items;
}

%group PlusMenu
%hook IGDSMenu
- (id)initWithMenuItems:(NSArray *)items { return %orig(IGTWithQuickControls(items)); }
- (id)initWithMenuItems:(NSArray *)items edr:(BOOL)edr { return %orig(IGTWithQuickControls(items), edr); }
- (id)initWithMenuItems:(NSArray *)items edr:(BOOL)edr headerLabelText:(id)header {
    return %orig(IGTWithQuickControls(items), edr, header);
}
- (id)initWithMenuItems:(NSArray *)items edr:(BOOL)edr headerLabelText:(id)header enableScrollToDismiss:(BOOL)scroll {
    return %orig(IGTWithQuickControls(items), edr, header, scroll);
}
- (id)initWithMenuItemsWithoutUIWindow:(NSArray *)items edr:(BOOL)edr headerLabelText:(id)header {
    return %orig(IGTWithQuickControls(items), edr, header);
}
%end
%end

// Per-chat "Hide That I'm Typing" (the global switch is in Privacy.xm). Typing only happens in the open chat.
%group ChatTyping
%hook IGDirectTypingStatusService
- (void)updateOutgoingStatusIsActive:(BOOL)active threadKey:(id)key threadMetadata:(id)metadata typingStatusType:(NSInteger)type {
    NSString *threadId = IGTThreadId(gOpenThread);
    if (active && threadId.length && IGTFlag(IGTChatKey(@"chatHideTyping", threadId))) return;
    %orig;
}
%end
%end

#pragma mark - Notes

static char kNoteGestureKey;

%group NoteCopy
%hook IGDirectNotesTrayUserCell
- (void)layoutSubviews {
    %orig;
    UIView *note = [self respondsToSelector:@selector(userNoteView)] ? [self userNoteView] : nil;
    if (![note isKindOfClass:UIView.class] || objc_getAssociatedObject(note, &kNoteGestureKey)) return;
    __weak UIView *weakNote = note;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) {
        if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"holdToCopyNote") || !weakNote) return;
        NSString *text = IGTLongestText(weakNote);
        if (!text.length) { IGTToast(@"This note has no text"); return; }
        UIPasteboard.generalPasteboard.string = text;
        IGTToast(@"Note copied");
    };
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    press.minimumPressDuration = 0.35; // before Instagram's own long-press menu on the cell
    [note addGestureRecognizer:press];
    objc_setAssociatedObject(note, &kNoteGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

#pragma mark - Swipe up for disappearing messages

%group SwipeUp
%hook IGDirectDisappearingModeSwipeHandler
- (void)handleBottomSwipeableScrollUpdate {
    if ([IGTString(@"swipeUpDisappearing") isEqualToString:@"off"]) return;
    %orig;
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    gRecentMessages = [NSCache new];
    gRecentMessages.countLimit = 2000;
    gMyUnsends = [NSMutableSet set];
    gNotedUnsends = [NSMutableSet set];

    Class delta = objc_getClass("IGDirectRealtimeIrisThreadDelta");
    Class matcher = objc_getClass("IGDirectRealtimeIrisThreadDeltaMatcher");
    SEL matchBool = @selector(matchBooleanAddItem:removeItem:replaceItem:mutateItem:mutateThreadMetadata:markSeen:replaceThreadMetadata:removeThread:markSeenDisappearingMessages:refetchItem:);
    SEL match = @selector(match:addItem:removeItem:replaceItem:mutateItem:mutateThreadMetadata:markSeen:replaceThreadMetadata:removeThread:markSeenDisappearingMessages:refetchItem:);
    Class removeProc = objc_getClass("IGDirectMessageOutgoingUpdateRemoveMessagesMutationProcessor");
    if (IGTCanHook(delta, matchBool, @"keep unsent") && IGTCanHook(object_getClass(matcher), match, @"keep unsent")
        && IGTCanHook(removeProc, @selector(initWithDirectRepo:networker:threadId:messageKeys:reason:dataProvider:), @"keep unsent"))
        %init(Unsent);

    Class inbox = objc_getClass("_TtC27IGDirectInboxViewController27IGDirectInboxViewController");
    if (IGTCanHook(inbox, @selector(refreshDidStart), @"ask before inbox refresh")) %init(InboxRefresh, IGDirectInboxViewController = inbox);

    Class thread = objc_getClass("IGDirectThreadViewController");
    Class composer = objc_getClass("_TtC16IGDirectComposer16IGDirectComposer");
    Class overflow = objc_getClass("IGDirectComposerOverflowController");
    if (IGTCanHook(thread, @selector(viewDidAppear:), @"quick controls") && IGTCanHook(thread, @selector(viewDidDisappear:), @"quick controls")
        && IGTCanHook(composer, @selector(presentOverflowButtonMenuWithSender:), @"quick controls")
        && IGTCanHook(overflow, @selector(presentMenuItemGroupWithSender:), @"quick controls")) {
        %init(QuickControls, IGDirectComposer = composer);
        Class menu = objc_getClass("IGDSMenu");
        if (IGTCanHook(menu, @selector(initWithMenuItems:), @"quick controls + menu")
            && IGTCanHook(menu, @selector(initWithMenuItems:edr:), @"quick controls + menu")
            && IGTCanHook(menu, @selector(initWithMenuItems:edr:headerLabelText:), @"quick controls + menu")
            && IGTCanHook(menu, @selector(initWithMenuItems:edr:headerLabelText:enableScrollToDismiss:), @"quick controls + menu")
            && IGTCanHook(menu, @selector(initWithMenuItemsWithoutUIWindow:edr:headerLabelText:), @"quick controls + menu"))
            %init(PlusMenu);
        if (IGTCanHook(objc_getClass("IGDirectTypingStatusService"),
                       @selector(updateOutgoingStatusIsActive:threadKey:threadMetadata:typingStatusType:), @"per-chat typing"))
            %init(ChatTyping);
    }

    Class noteCell = objc_getClass("_TtC23IGDirectNotesTrayUserUI25IGDirectNotesTrayUserCell");
    if (IGTCanHook(noteCell, @selector(layoutSubviews), @"hold to copy note")) %init(NoteCopy, IGDirectNotesTrayUserCell = noteCell);

    if (IGTCanHook(objc_getClass("IGDirectDisappearingModeSwipeHandler"), @selector(handleBottomSwipeableScrollUpdate), @"swipe-up disappearing"))
        %init(SwipeUp);
}
