// Messages page: keep unsent messages (marked in the chat, with alerts and a log),
// Quick Controls (a per-chat panel from the + menu or a floating button), hold a note to copy it,
// and turning off swipe-up into disappearing messages.
#import "IGT.h"
#import <objc/message.h>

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

static NSString *const kUnsentLogKey = @"grx.unsentMessages"; // not a setting (grx.unsentLog is the Keep a Log switch): newest-first array of dictionaries
static NSMutableSet *gMyUnsends;      // server ids of messages you unsent in this session (also the lock for both sets)
static NSMutableSet *gNotedUnsends;   // ids already alerted/logged (an unsend can be applied more than once)

@interface IGDirectCache : NSObject
- (id)publishedThreadSet;
- (void)fetchThreadWithThreadId:(NSString *)threadId completion:(void (^)(id thread))completion;
@end

// A field of Instagram's DM models. On 460 some (the cache's thread updates) are
// generated with no compiled ivars and answer only by key; RyukGram 2.2.0 reads them the same way.
static id IGTField(id obj, NSString *key) {
    return IGTSafeValue(obj, key) ?: IGTIvar(obj, [@"_" stringByAppendingString:key].UTF8String);
}

static __weak id gApplicator; // IGDirectCacheUpdatesApplicator: its cache and user map serve both unsend paths

// The chat (an IGDirectPublishedThread: its people and messages) when Instagram has it in memory, else nil.
static id IGTCachedThread(NSString *threadId) {
    NSDictionary *byId = IGTIvar(IGTObjGetter(IGTIvar(gApplicator, "_cache"), @selector(publishedThreadSet)), "_threadsByThreadId");
    return threadId && [byId isKindOfClass:NSDictionary.class] ? byId[threadId] : nil;
}

static id IGTMessageIn(id thread, NSString *serverId) {
    NSDictionary *byServerId = IGTIvar(IGTIvar(thread, "_publishedMessageSet"), "_messagesByServerId");
    return [byServerId isKindOfClass:NSDictionary.class] ? byServerId[serverId] : nil;
}

static NSString *IGTMessageText(id message) {
    NSString *text = IGTIvar(IGTIvar(message, "_content"), "_text_string");
    return [text isKindOfClass:NSString.class] && text.length ? text : nil;
}

static NSString *IGTMessageSender(id message) {
    NSString *pk = IGTIvar(IGTIvar(message, "_metadata"), "_senderPk");
    return [pk isKindOfClass:NSString.class] ? pk : nil;
}

static BOOL IGTIsMine(NSString *serverId, NSString *sender) {
    @synchronized (gMyUnsends) { if ([gMyUnsends containsObject:serverId]) return YES; }
    NSString *me = [NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"];
    return me.length && [sender isEqualToString:me];
}

// "Ahmet": the sender as Instagram already knows them (full name, else username), from the chat's people, else
// the user map; never fetches from the server.
static NSString *IGTSenderName(id thread, id userMap, NSString *pk) {
    if (!pk) return nil;
    id sender = nil;
    NSArray *users = IGTIvar(IGTIvar(thread, "_metadata"), "_users");
    if ([users isKindOfClass:NSArray.class])
        for (id user in users) if ([[IGTSafeValue(user, @"pk") description] isEqualToString:pk]) sender = user;
    if (!sender && [userMap respondsToSelector:@selector(existingObjectWithPK:)])
        sender = ((id (*)(id, SEL, id))objc_msgSend)(userMap, @selector(existingObjectWithPK:), pk);
    for (NSString *key in @[@"fullName", @"username"]) {
        id name = IGTSafeValue(sender, key);
        if ([name isKindOfClass:NSString.class] && [name length]) return name;
    }
    return nil;
}

// Alerts and logs one unsent message. `thread` and `message` are nil when the chat isn't in memory (you're on the
// feed); it's then read from Instagram's database on the phone.
static void IGTNoteUnsent(NSString *serverId, NSString *threadId, id thread, id message) {
    @synchronized (gMyUnsends) {
        if ([gNotedUnsends containsObject:serverId]) return;
        if (gNotedUnsends.count > 2000) [gNotedUnsends removeAllObjects]; // grows per unsend; a reset only risks one repeat alert
        [gNotedUnsends addObject:serverId];
    }
    id userMap = IGTIvar(gApplicator, "_userMap");
    void (^note)(id) = ^(id chat) {
        id found = message ?: IGTMessageIn(chat, serverId);
        NSString *text = IGTMessageText(found), *sender = IGTMessageSender(found);
        if (IGTIsMine(serverId, sender)) return; // yours, unsent on another device
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *name = IGTSenderName(chat, userMap, sender);
            // Without the message there's no telling who sent it, only which chat it was in.
            id title = name ? nil : IGTObjGetter(chat, @selector(displayName));
            if (![title isKindOfClass:NSString.class] || ![title length]) title = nil;
            if (!name) IGTLog(@"unsent: no sender name (chat %d, message %d, sender %d)", chat != nil, found != nil, sender != nil);
            if (IGTFlag(@"alertUnsent"))
                IGTToast(text && name ? [NSString stringWithFormat:@"%@ unsent their message: \"%@\"", name, text]
                         : name ? [NSString stringWithFormat:@"%@ unsent a message", name]
                         : title ? [NSString stringWithFormat:@"A message in your chat with %@ was unsent", title]
                         : @"Someone unsent a message");
            if (!IGTFlag(@"unsentLog")) return;
            NSMutableDictionary *entry = [@{ @"id": serverId, @"text": text ?: @"(a message)", @"date": NSDate.date } mutableCopy];
            if (sender) entry[@"user"] = sender;
            if (name) entry[@"name"] = name;
            if (title) entry[@"chat"] = title;
            NSArray *old = [NSUserDefaults.standardUserDefaults arrayForKey:kUnsentLogKey] ?: @[];
            NSArray *log = [@[entry] arrayByAddingObjectsFromArray:old];
            if (log.count > 300) log = [log subarrayWithRange:NSMakeRange(0, 300)];
            [NSUserDefaults.standardUserDefaults setObject:log forKey:kUnsentLogKey];
        });
    };
    IGDirectCache *cache = IGTIvar(gApplicator, "_cache");
    if (!thread && threadId && [cache respondsToSelector:@selector(fetchThreadWithThreadId:completion:)])
        [cache fetchThreadWithThreadId:threadId completion:note];
    else note(thread);
}

#pragma mark - Mark kept messages in the chat

static NSString *const kKeptUnsentKey = @"grx.keptUnsent"; // not a setting: server ids of kept messages, oldest first
static NSMutableOrderedSet<NSString *> *gKeptUnsent;      // main thread only
static Class gMessageCellClass;
static const NSInteger kUnsentMarkTag = 0x16D2;

@interface IGDirectMessageCell : UICollectionViewCell @end

// The message's server id: viewModel.messageMetadata's serverId, messageServerId or key, as RyukGram reads it on 460.
static NSString *IGTCellServerId(UIView *cell) {
    id viewModel = IGTObjGetter(cell, @selector(viewModel)) ?: IGTField(cell, @"viewModel");
    id meta = IGTObjGetter(viewModel, @selector(messageMetadata)) ?: IGTField(viewModel, @"messageMetadata");
    id key = IGTField(meta, @"key");
    id serverId = IGTField(meta, @"serverId") ?: IGTField(meta, @"messageServerId") ?: IGTField(key, @"messageServerId") ?: IGTField(key, @"serverId");
    if (![serverId isKindOfClass:NSString.class]) {
        static BOOL logged;
        if (!logged) { logged = YES; IGTLog(@"unsent mark: no message id (view model %@, metadata %@)", [viewModel class], [meta class]); }
        return nil;
    }
    return serverId;
}

// A red-orange ✕ on the bubble's top corner: right on their messages, left on yours. Instagram's own share and
// remix buttons sit beside the middle of a bubble, the avatar and reactions at its bottom.
static void IGTMarkUnsentCell(UIView *cell) {
    UIView *content = [cell isKindOfClass:UICollectionViewCell.class] ? ((UICollectionViewCell *)cell).contentView : cell;
    UIImageView *mark = (UIImageView *)[content viewWithTag:kUnsentMarkTag];
    if (!mark && !gKeptUnsent.count) return;
    UIView *bubble = IGTObjGetter(cell, @selector(messageContentContainerView));
    NSString *serverId = IGTFlag(@"markUnsent") && [bubble isKindOfClass:UIView.class] ? IGTCellServerId(cell) : nil;
    if (!serverId || ![gKeptUnsent containsObject:serverId]) { [mark removeFromSuperview]; return; }
    if (!mark) {
        mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"xmark.circle.fill"]];
        mark.tag = kUnsentMarkTag;
        mark.tintColor = [UIColor colorWithRed:1 green:0.27 blue:0 alpha:1];
        mark.bounds = CGRectMake(0, 0, 18, 18);
        mark.backgroundColor = UIColor.systemBackgroundColor; // fills the symbol's cut-out ✕, readable over photos
        mark.layer.cornerRadius = 9;
        mark.isAccessibilityElement = YES;
        mark.accessibilityLabel = @"Unsent";
        [content addSubview:mark];
    }
    CGRect b = [bubble convertRect:bubble.bounds toView:content];
    BOOL right = CGRectGetMaxX(b) + 24 <= CGRectGetWidth(content.bounds);
    mark.center = CGPointMake(right ? CGRectGetMaxX(b) - 2 : CGRectGetMinX(b) + 2, MAX(CGRectGetMinY(b) + 2, 9)); // 9: stays inside the cell
    [content bringSubviewToFront:mark];
}

static void IGTMarkCellsIn(UIView *view) {
    if (gMessageCellClass && [view isKindOfClass:gMessageCellClass]) { IGTMarkUnsentCell(view); return; }
    for (UIView *sub in view.subviews) IGTMarkCellsIn(sub);
}

static void IGTRememberKept(NSArray<NSString *> *serverIds) {
    if (!serverIds.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [gKeptUnsent addObjectsFromArray:serverIds];
        if (gKeptUnsent.count > 2000) [gKeptUnsent removeObjectsInRange:NSMakeRange(0, gKeptUnsent.count - 2000)];
        [NSUserDefaults.standardUserDefaults setObject:gKeptUnsent.array forKey:kKeptUnsentKey];
        IGTMarkCellsIn(IGTKeyWindow()); // the chat may be open right now
    });
}

// Kept messages are taken out of a "remove messages" update (IGDirectMessageUpdate) before Instagram runs it.
// Locally applied ones (yours) carry reason 0 for an unsend, 2 for "delete for you" (left alone), like RyukGram and
// Sparkle read them; incoming ones come from IGDThreadDeltaUpdateFactory, which only builds them for unsends.
static void IGTKeepRemovals(id update, NSString *threadId, BOOL incoming) {
    NSArray *keys = IGTIvar(update, "_removeMessages_messageKeys");
    if (![keys isKindOfClass:NSArray.class] || !keys.count) return;
    Ivar reasonIvar = class_getInstanceVariable(object_getClass(update), "_removeMessages_reason");
    const char *type = reasonIvar ? ivar_getTypeEncoding(reasonIvar) : NULL;
    NSInteger reason = type && !strcmp(type, "q") ? *(NSInteger *)((uint8_t *)(__bridge void *)update + ivar_getOffset(reasonIvar)) : -1;
    IGTLog(@"unsent: %lu removed in %@, reason %ld%@", (unsigned long)keys.count, threadId, (long)reason, incoming ? @" (incoming)" : @"");
    if (!incoming && reason != 0) return;
    if (![threadId isKindOfClass:NSString.class]) threadId = nil;
    id thread = IGTCachedThread(threadId);
    NSMutableArray *removed = [NSMutableArray array], *kept = [NSMutableArray array];
    for (id key in keys) {
        NSString *serverId = IGTIvar(key, "_messageServerId");
        if (![serverId isKindOfClass:NSString.class]) { [removed addObject:key]; continue; }
        id message = IGTMessageIn(thread, serverId);
        BOOL mine = IGTIsMine(serverId, IGTMessageSender(message));
        if (!mine) IGTNoteUnsent(serverId, threadId, thread, message);
        if (!IGTFlag(@"keepUnsent") || (mine && !IGTFlag(@"keepMineToo"))) [removed addObject:key];
        else [kept addObject:serverId];
    }
    IGTRememberKept(kept);
    if (kept.count) IGTLog(@"unsent: kept %lu of %lu", (unsigned long)kept.count, (unsigned long)keys.count);
    if (removed.count < keys.count) object_setIvar(update, class_getInstanceVariable(object_getClass(update), "_removeMessages_messageKeys"), removed);
}

// One entry of _applyThreadUpdates: (460: its threadUpdates list, else one threadUpdate) and its thread id.
static void IGTKeepUnsent(id cacheUpdate) {
    NSArray *threadUpdates = IGTField(cacheUpdate, @"threadUpdates");
    if (![threadUpdates isKindOfClass:NSArray.class]) {
        id one = IGTField(cacheUpdate, @"threadUpdate");
        threadUpdates = one ? @[one] : nil;
    }
    if (!threadUpdates) {
        static BOOL logged;
        if (!logged) { logged = YES; IGTLog(@"unsent: no thread updates in %@", [cacheUpdate class]); }
        return;
    }
    NSString *threadId = IGTField(cacheUpdate, @"threadId");
    for (id threadUpdate in threadUpdates) IGTKeepRemovals(IGTField(threadUpdate, @"messageUpdate"), threadId, NO);
}

// The "remove messages" updates inside what IGDThreadDeltaUpdateFactory builds (an MDCore update wrapping a cache
// thread update, its thread updates, their message update); found by key so a changed wrapper still reads.
static void IGTFindRemovals(id obj, int depth, NSMutableArray *out) {
    if (!obj || depth > 5) return;
    if ([obj isKindOfClass:NSArray.class]) { for (id o in (NSArray *)obj) IGTFindRemovals(o, depth + 1, out); return; }
    if (class_getInstanceVariable(object_getClass(obj), "_removeMessages_messageKeys")) { [out addObject:obj]; return; }
    for (NSString *key in @[@"threadUpdates", @"threadUpdate", @"messageUpdate"]) IGTFindRemovals(IGTField(obj, key), depth + 1, out);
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
        NSString *from = e[@"name"] ?: (e[@"user"] ? [NSString stringWithFormat:@"user %@", e[@"user"]] : nil);
        NSString *who = from ? [@" · from " stringByAppendingString:from] : e[@"chat"] ? [@" · chat with " stringByAppendingString:e[@"chat"]] : @"";
        [rows addObject:@{ @"title": text ?: @"", @"subtitle": [when stringByAppendingString:who],
                           @"action": [^(UINavigationController *nav) { UIPasteboard.generalPasteboard.string = text; IGTToast(@"Copied"); } copy] }];
    }
    return @[
        @{ @"footer": rows.count ? @"Tap a message to copy it. Photos, videos and messages no longer on this phone show without text."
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
%hook IGDirectCacheUpdatesApplicator
- (void)_applyThreadUpdates:(NSArray *)updates completion:(id)completion userAccess:(id)access {
    static BOOL logged;
    if (!logged && [updates isKindOfClass:NSArray.class] && updates.count) { logged = YES; IGTLog(@"unsent: watching %@ updates", [updates.firstObject class]); }
    gApplicator = self;
    if ([updates isKindOfClass:NSArray.class]) for (id update in updates) IGTKeepUnsent(update);
    %orig;
}
%end

// Your own unsends: remember their ids so Keep Mine Too can tell them apart.
%hook IGDirectMessageOutgoingUpdateRemoveMessagesMutationProcessor
- (id)initWithDirectRepo:(id)repo networker:(id)networker threadId:(id)threadId messageKeys:(NSArray *)keys reason:(NSInteger)reason dataProvider:(id)provider {
    if ([keys isKindOfClass:NSArray.class])
        for (id key in keys) {
            NSString *serverId = IGTIvar(key, "_messageServerId");
            if ([serverId isKindOfClass:NSString.class]) @synchronized (gMyUnsends) {
                if (gMyUnsends.count > 2000) [gMyUnsends removeAllObjects];
                [gMyUnsends addObject:serverId];
            }
        }
    return %orig;
}
%end
%end

// Known from the start, so an unsend that arrives before any other update still finds its chat.
%group UnsentCache
%hook IGDirectCacheUpdatesApplicator
- (id)initWithDirectCache:(id)cache user:(id)user userMap:(id)userMap gatingService:(id)gating launcherSet:(id)launcherSet analyticsLogger:(id)logger {
    id applicator = %orig;
    gApplicator = applicator;
    return applicator;
}
%end
%end

// Someone else's unsend on 460 never reaches _applyThreadUpdates:; it's built here from the realtime delta
// (RyukGram 2.2.0 hooks this too). Its "remove messages" update is trimmed the same way before it's applied.
%group IncomingUnsent
%hook IGDThreadDeltaUpdateFactory
- (id)removeItemUpdatesForThreadId:(id)threadId itemId:(id)itemId sequenceId:(id)sequenceId {
    id updates = %orig;
    NSMutableArray *removals = [NSMutableArray array];
    IGTFindRemovals(updates, 0, removals);
    NSString *thread = [threadId isKindOfClass:NSString.class] ? threadId : [threadId description];
    if (!removals.count) IGTLog(@"unsent: incoming %@ in %@, no removal found in %@", itemId, thread, [updates class]);
    for (id update in removals) IGTKeepRemovals(update, thread, YES);
    return updates;
}
%end
%end

%group MarkUnsent
%hook IGDirectMessageCell
- (void)configureWithViewModel:(id)viewModel ringViewSpecFactory:(id)factory mobileConfig:(id)config {
    %orig;
    IGTMarkUnsentCell(self);
}
- (void)layoutSubviews {
    %orig;
    IGTMarkUnsentCell(self);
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
    gMyUnsends = [NSMutableSet set];
    gNotedUnsends = [NSMutableSet set];
    // Up to 0.9.52 the log was saved over its own switch (grx.unsentLog), which turned the log off.
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSArray *misplaced = [d arrayForKey:@"grx.unsentLog"];
    if (misplaced) {
        if (![d objectForKey:kUnsentLogKey]) [d setObject:misplaced forKey:kUnsentLogKey];
        [d removeObjectForKey:@"grx.unsentLog"];
    }
    gKeptUnsent = [NSMutableOrderedSet orderedSetWithArray:[NSUserDefaults.standardUserDefaults arrayForKey:kKeptUnsentKey] ?: @[]];

    Class applicator = objc_getClass("IGDirectCacheUpdatesApplicator");
    Class removeProc = objc_getClass("IGDirectMessageOutgoingUpdateRemoveMessagesMutationProcessor");
    if (IGTCanHook(applicator, @selector(_applyThreadUpdates:completion:userAccess:), @"keep unsent")
        && IGTCanHook(removeProc, @selector(initWithDirectRepo:networker:threadId:messageKeys:reason:dataProvider:), @"keep unsent"))
        %init(Unsent);
    if (IGTCanHook(applicator, @selector(initWithDirectCache:user:userMap:gatingService:launcherSet:analyticsLogger:), @"unsent sender names"))
        %init(UnsentCache);

    Class deltaFactory = objc_getClass("IGDThreadDeltaUpdateFactory");
    if (IGTCanHook(deltaFactory, @selector(removeItemUpdatesForThreadId:itemId:sequenceId:), @"keep unsent (incoming)"))
        %init(IncomingUnsent);

    Class messageCell = objc_getClass("_TtC19IGDirectMessageCell19IGDirectMessageCell");
    if (IGTCanHook(messageCell, @selector(configureWithViewModel:ringViewSpecFactory:mobileConfig:), @"mark unsent")
        && IGTCanHook(messageCell, @selector(layoutSubviews), @"mark unsent")) {
        gMessageCellClass = messageCell;
        %init(MarkUnsent, IGDirectMessageCell = messageCell);
    }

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
