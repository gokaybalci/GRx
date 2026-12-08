// Privacy page hooks: your own story and DM seen signals, typing, in-app banners, copied links.
#import "IGT.h"
#import <objc/message.h>

@interface IGStoryItemSeenStateHandler : NSObject
- (BOOL)markItemAsSeen;
@end
@interface IGStoryViewerViewController : UIViewController @end
@interface IGStoryViewerMessageSendService : NSObject @end
@interface IGDirectTypingStatusService : NSObject @end
@interface IGDirectThreadViewController : UIViewController @end
@interface IGDirectThreadLastSeenMessageTracker : NSObject
- (void)markLastMessageAsSeen;
- (void)beginTracking;
@end
@interface IGDirectThreadViewFeatureManager : NSObject @end
@interface IGNotificationBar : NSObject @end

@protocol IGTPrivacyModels <NSObject>
@optional
- (id)userSession;
- (id)storySeenStateStore;
- (id)focusedSectionContext;
- (id)itemSeenStateHandler;
- (id)reelToLatestSeenMediaDateMap;
- (void)setLatestSeenMediaDateFromLocalView:(id)date forReelPK:(id)pk;
- (id)threadInfoProvider;
- (id)threadMetadata;
- (BOOL)isFromBackgroundAccount;
- (id)threadId;
@end

#pragma mark - Lists

// Same "grx." prefix Settings.mm stores under, so backups include these.
static NSString *IGTListKey(NSString *key) { return [@"grx." stringByAppendingString:key]; }

NSDictionary<NSString *, NSString *> *IGTPrivacyList(NSString *key) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:IGTListKey(key)];
    return [v isKindOfClass:NSDictionary.class] ? v : @{};
}

void IGTPrivacyListSet(NSString *key, NSString *id_, NSString *name) {
    NSMutableDictionary *list = [IGTPrivacyList(key) mutableCopy];
    list[id_] = name;
    IGTSet(key, list);
}

NSArray<NSArray<NSString *> *> *IGTPrivacyRecent(NSString *key) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:IGTListKey(key)];
    return [v isKindOfClass:NSArray.class] ? v : @[];
}

// Newest first, 20 at most. Written directly: IGTSet's change notification would reload chat themes on every story.
static void IGTPrivacyRecentAdd(NSString *key, NSString *id_, NSString *name) {
    if (!id_.length || !name.length) return;
    NSMutableArray *recent = [NSMutableArray arrayWithObject:@[id_, name]];
    for (NSArray *r in IGTPrivacyRecent(key))
        if ([r isKindOfClass:NSArray.class] && r.count == 2 && ![r[0] isEqual:id_] && recent.count < 20) [recent addObject:r];
    [NSUserDefaults.standardUserDefaults setObject:recent forKey:IGTListKey(key)];
}

static id IGTGet(id obj, SEL sel) { return [obj respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(obj, sel) : nil; }

static NSString *IGTText(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

#pragma mark - Stories

// The story most recently kept unseen; the eye button, a like or a reply marks it seen on purpose.
static __weak id gPendingSeenHandler;
static __weak UIViewController *gStoryViewer;
static BOOL gBypassSeenBlock;

void IGTMarkCurrentStorySeen(BOOL quiet) {
    // The story on screen first: the last held-back handler can be gone (weak) or belong to an earlier story.
    id handler = IGTGet(IGTGet(gStoryViewer, @selector(focusedSectionContext)), @selector(itemSeenStateHandler)) ?: gPendingSeenHandler;
    if (!handler) {
        IGTLog(@"mark seen: no handler (viewer %@, pending %@)", gStoryViewer ? @"yes" : @"no", gPendingSeenHandler ? @"yes" : @"no");
        if (!quiet) IGTToast(@"Nothing to mark seen");
        return;
    }
    gBypassSeenBlock = YES;
    BOOL sent = [handler markItemAsSeen];
    IGTLog(@"mark seen: %@", sent ? @"sent" : @"Instagram had nothing to send");
    gBypassSeenBlock = NO;
    gPendingSeenHandler = nil;
    if (!quiet) IGTToast(@"Marked seen");
}

// The story on screen as an IGMedia (the item is either one or a wrapper exposing -media).
static id IGTCurrentStoryMedia(void) {
    id item = IGTGet(gStoryViewer, @selector(currentStoryItem));
    return [item isKindOfClass:objc_getClass("IGMedia")] ? item : IGTGet(item, @selector(media));
}

// Shows the story as watched on this phone only: Instagram's local seen-state store, which drives the tray rings.
static void IGTRememberStoryLocally(id media, NSString *reelPK) {
    id store = IGTGet(IGTGet(gStoryViewer, @selector(userSession)), @selector(storySeenStateStore));
    id date = IGTSafeValue(media, @"takenAtDate");
    if (!reelPK || ![date isKindOfClass:NSDate.class]
        || ![store respondsToSelector:@selector(setLatestSeenMediaDateFromLocalView:forReelPK:)]) return;
    NSDate *latest = IGTGet(store, @selector(reelToLatestSeenMediaDateMap))[reelPK];
    if ([latest isKindOfClass:NSDate.class] && [latest compare:date] != NSOrderedAscending) return; // never move back
    [store setLatestSeenMediaDateFromLocalView:date forReelPK:reelPK];
}

%group StorySeen
%hook IGStoryItemSeenStateHandler
- (BOOL)markItemAsSeen {
    if (!IGTFlag(@"noStorySeen") || gBypassSeenBlock) return %orig;
    id media = IGTCurrentStoryMedia();
    id user = IGTSafeValue(media, @"user");
    NSString *username = IGTText(IGTSafeValue(user, @"username"));
    NSString *pk = IGTText(IGTSafeValue(user, @"pk"));
    IGTPrivacyRecentAdd(@"storyRecentOwners", username, username);
    if (username && IGTPrivacyList(@"storyAlwaysSeen")[username]) return %orig;
    static BOOL logged;
    if (!logged) { logged = YES; IGTLog(@"story seen held back (first this launch)"); }
    gPendingSeenHandler = self;
    if (IGTFlag(@"rememberWatchedStories")) IGTRememberStoryLocally(media, pk);
    return NO;
}
%end
%end

%group StoryViewer
%hook IGStoryViewerViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gStoryViewer = self;
}
%end
%end

%group StoryReply
%hook IGStoryViewerMessageSendService
- (void)sendMessageWithText:(id)text quickReaction:(id)reaction giphyModel:(id)giphy suggestedGiphy:(id)suggested storeSticker:(id)sticker sendAttributionEntryPoint:(id)entry {
    %orig;
    if (IGTFlag(@"markSeenOnStoryReply")) IGTMarkCurrentStorySeen(YES);
}
- (void)sendVoiceMessageWithUrl:(id)url waveform:(id)waveform duration:(double)duration aiVoiceEffectApplied:(BOOL)effect {
    %orig;
    if (IGTFlag(@"markSeenOnStoryReply")) IGTMarkCurrentStorySeen(YES);
}
%end
%end

#pragma mark - Messages

// The open chat, and the tracker whose "seen" was last held back (one per open chat).
static __weak UIViewController *gThreadVC;
static __weak id gPendingTracker;
static BOOL gBypassDMSeen;
static const NSInteger kSeenButtonTag = 0x16C3;

static NSString *IGTThreadId(UIViewController *vc) { return IGTText(IGTGet(vc, @selector(threadId))); }

static NSString *IGTThreadName(UIViewController *vc) {
    id metadata = IGTGet(IGTGet(IGTIvar(vc, "_threadSession"), @selector(threadInfoProvider)), @selector(threadMetadata));
    NSString *title = IGTText(IGTSafeValue(metadata, @"threadTitle"));
    if (title.length) return title;
    NSMutableArray *names = [NSMutableArray array];
    id users = IGTSafeValue(metadata, @"users");
    if ([users isKindOfClass:NSArray.class])
        for (id u in users) { NSString *n = IGTText(IGTSafeValue(u, @"username")); if (n.length) [names addObject:n]; }
    return names.count ? [names componentsJoinedByString:@", "] : nil;
}

static BOOL IGTHoldDMSeen(void) {
    if (gBypassDMSeen || ![IGTString(@"dmSeenMode") isEqualToString:@"all"]) return NO;
    NSString *tid = IGTThreadId(gThreadVC);
    return !(tid && IGTPrivacyList(@"dmAlwaysSeen")[tid]);
}

static void IGTMarkChatSeen(BOOL quiet) {
    id tracker = gPendingTracker;
    if (!tracker) { if (!quiet) IGTToast(@"Nothing to mark seen"); return; }
    gBypassDMSeen = YES;
    IGTLog(@"DM seen: eye/auto mark seen");
    [tracker markLastMessageAsSeen];
    gBypassDMSeen = NO;
    if (!quiet) IGTToast(@"Marked seen");
}

static void IGTUpdateSeenButton(UIViewController *vc) {
    UIView *root = vc.view;
    UIButton *button = (UIButton *)[root viewWithTag:kSeenButtonTag];
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) { IGTMarkChatSeen(NO); }]];
        [button setImage:[UIImage systemImageNamed:@"eye.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17]]
                forState:UIControlStateNormal];
        button.tintColor = UIColor.whiteColor;
        button.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.85];
        button.layer.cornerRadius = 20;
        button.accessibilityLabel = @"Mark chat seen";
        button.tag = kSeenButtonTag;
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:button];
        // Right edge, under the chat header.
        [NSLayoutConstraint activateConstraints:@[
            [button.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-12],
            [button.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:64],
            [button.widthAnchor constraintEqualToConstant:40],
            [button.heightAnchor constraintEqualToConstant:40],
        ]];
    }
    button.hidden = ![IGTString(@"dmSeenButton") isEqualToString:@"button"] || !IGTHoldDMSeen();
    [root bringSubviewToFront:button];
}

%group ThreadView
%hook IGDirectThreadViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gThreadVC = self;
    IGTPrivacyRecentAdd(@"dmRecentChats", IGTThreadId(self), IGTThreadName(self));
    IGTUpdateSeenButton(self);
    IGTLog(@"DM seen: chat appeared hold=%d tracker=%@", IGTHoldDMSeen(), gPendingTracker ? @"yes" : @"no");
    if (!IGTHoldDMSeen()) { // the tracker can start before this screen appears and hold an always-seen chat
        gBypassDMSeen = YES;
        [gPendingTracker beginTracking];
        gBypassDMSeen = NO;
        IGTMarkChatSeen(YES);
    }
}
%end
%end

%group DMSeen
%hook IGDirectThreadLastSeenMessageTracker
// 458's Swift code calls updateLastSeenMessage directly (past the hooks below), but it does nothing until tracking
// starts; markLastMessageAsSeen still works without it.
- (void)beginTracking {
    IGTLog(@"DM seen: beginTracking hold=%d", IGTHoldDMSeen());
    gPendingTracker = self;
    if (IGTHoldDMSeen()) return;
    %orig;
}
- (void)updateLastSeenMessage {
    IGTLog(@"DM seen: updateLastSeenMessage hold=%d", IGTHoldDMSeen());
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
- (void)markLastMessageAsSeen {
    IGTLog(@"DM seen: markLastMessageAsSeen hold=%d", IGTHoldDMSeen());
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
- (void)markNewestMessageSeenAfterUpdateAwayFromBottomWithIsEnabled:(id)enabled isActiveAndNearBottom:(id)near {
    IGTLog(@"DM seen: markNewest hold=%d", IGTHoldDMSeen());
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
%end
%end

// shortcut: diagnostic only (which path sends DM seen on 458); remove once DM seen is fixed.
%group SeenTrace
%hook IGDirectOutgoingUpdateService
- (id)sendMessageUpdate:(id)update messageId:(id)mid threadKey:(id)key originalMessageClientContext:(id)ctx sentDate:(id)date productType:(NSInteger)type foaS2SLogger:(id)a igdS2SLogger:(id)b isTAMMessage:(BOOL)tam isInstamadillo:(BOOL)im isInstamadilloTTLC:(BOOL)ttlc {
    IGTLog(@"DM trace: sendMessageUpdate markSeen=%@ hold=%d", IGTIvar(update, "_markSeen_type") ? @"yes" : @"no", IGTHoldDMSeen());
    return %orig;
}
- (id)sendBatchMessageUpdate:(id)update messageIds:(id)ids threadKey:(id)key messageClientContexts:(id)ctx {
    IGTLog(@"DM trace: sendBatchMessageUpdate hold=%d", IGTHoldDMSeen());
    return %orig;
}
- (id)sendThreadUpdate:(id)update threadKey:(id)key {
    IGTLog(@"DM trace: sendThreadUpdate read=%@ hold=%d", IGTSafeValue(update, @"read"), IGTHoldDMSeen());
    return %orig;
}
%end
%end

%group SeenOnSend
%hook IGDirectThreadViewFeatureManager
- (void)composerContentDidSendMessageWithContent:(id)content {
    %orig;
    if (IGTFlag(@"dmSeenOnSend")) IGTMarkChatSeen(YES);
}
%end
%end

%group Typing
%hook IGDirectTypingStatusService
- (void)updateOutgoingStatusIsActive:(BOOL)active threadKey:(id)key threadMetadata:(id)metadata typingStatusType:(NSInteger)type {
    if (active && IGTFlag(@"hideTyping")) return; // "stopped typing" still goes through
    %orig;
}
%end
%end

#pragma mark - Banners

static BOOL IGTHideBanner(id options) {
    if ([options respondsToSelector:@selector(isFromBackgroundAccount)] && [options isFromBackgroundAccount])
        return IGTFlag(@"hideOtherAccountBanners");
    return IGTFlag(IGTText(IGTGet(options, @selector(threadId))).length ? @"hideMessageBanners" : @"hideActivityBanners");
}

%group Banners
%hook IGNotificationBar
- (void)showWithImage:(id)image attributedTitle:(id)title attributedSubtitle:(id)subtitle attributedBody:(id)body module:(id)module actionSource:(NSUInteger)source options:(id)options block:(id)block notificationHandler:(id)handler {
    if (IGTHideBanner(options)) return;
    %orig;
}
- (void)showWithImage:(id)image attributedTitle:(id)title attributedSubtitle:(id)subtitle attributedBody:(id)body module:(id)module actionSource:(NSUInteger)source options:(id)options block:(id)block notificationHandler:(id)handler onImpression:(id)impression {
    if (IGTHideBanner(options)) return;
    %orig;
}
%end
%end

#pragma mark - Copied links

static NSString *IGTCleanLink(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSURLComponents *c = [NSURLComponents componentsWithString:trimmed];
    NSString *host = c.host.lowercaseString;
    if (!c.queryItems.count || !([host isEqualToString:@"instagram.com"] || [host hasSuffix:@".instagram.com"]
                                 || [host isEqualToString:@"instagr.am"])) return text;
    NSArray *tracking = @[@"igsh", @"igshid", @"ig_rid", @"ig_mid", @"fbclid", @"si"];
    NSMutableArray *keep = [NSMutableArray array];
    for (NSURLQueryItem *q in c.queryItems)
        if (![q.name hasPrefix:@"utm_"] && ![tracking containsObject:q.name]) [keep addObject:q];
    c.queryItems = keep.count ? keep : nil;
    return c.string ?: text;
}

%group Links
%hook UIPasteboard
- (void)setString:(NSString *)string {
    %orig(IGTFlag(@"cleanCopiedLinks") && string ? IGTCleanLink(string) : string);
}
- (void)setURL:(NSURL *)url {
    NSURL *clean = IGTFlag(@"cleanCopiedLinks") && url.absoluteString ? [NSURL URLWithString:IGTCleanLink(url.absoluteString)] : nil;
    %orig(clean ?: url);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class seen = objc_getClass("_TtC27IGStoryItemSeenStateHandler27IGStoryItemSeenStateHandler");
    if (IGTCanHook(seen, @selector(markItemAsSeen), @"story seen"))
        %init(StorySeen, IGStoryItemSeenStateHandler = seen);
    if (IGTCanHook(objc_getClass("IGStoryViewerViewController"), @selector(viewDidAppear:), @"story seen owner"))
        %init(StoryViewer);
    Class reply = objc_getClass("_TtC31IGStoryViewerMessageSendService31IGStoryViewerMessageSendService");
    if (IGTCanHook(reply, @selector(sendMessageWithText:quickReaction:giphyModel:suggestedGiphy:storeSticker:sendAttributionEntryPoint:), @"story reply seen")
        && IGTCanHook(reply, @selector(sendVoiceMessageWithUrl:waveform:duration:aiVoiceEffectApplied:), @"story reply seen"))
        %init(StoryReply, IGStoryViewerMessageSendService = reply);

    Class tracker = objc_getClass("_TtC36IGDirectThreadLastSeenMessageTracker36IGDirectThreadLastSeenMessageTracker");
    if (IGTCanHook(tracker, @selector(beginTracking), @"DM seen")
        && IGTCanHook(tracker, @selector(updateLastSeenMessage), @"DM seen")
        && IGTCanHook(tracker, @selector(markLastMessageAsSeen), @"DM seen")
        && IGTCanHook(tracker, @selector(markNewestMessageSeenAfterUpdateAwayFromBottomWithIsEnabled:isActiveAndNearBottom:), @"DM seen")
        && IGTCanHook(objc_getClass("IGDirectThreadViewController"), @selector(viewDidAppear:), @"DM seen button")) {
        %init(DMSeen, IGDirectThreadLastSeenMessageTracker = tracker);
        %init(ThreadView);
        %init(SeenTrace);
        if (IGTCanHook(objc_getClass("IGDirectThreadViewFeatureManager"), @selector(composerContentDidSendMessageWithContent:), @"DM seen on send"))
            %init(SeenOnSend);
    }
    if (IGTCanHook(objc_getClass("IGDirectTypingStatusService"),
                   @selector(updateOutgoingStatusIsActive:threadKey:threadMetadata:typingStatusType:), @"typing"))
        %init(Typing);

    Class bar = objc_getClass("IGNotificationBar");
    if (IGTCanHook(bar, @selector(showWithImage:attributedTitle:attributedSubtitle:attributedBody:module:actionSource:options:block:notificationHandler:), @"banners")
        && IGTCanHook(bar, @selector(showWithImage:attributedTitle:attributedSubtitle:attributedBody:module:actionSource:options:block:notificationHandler:onImpression:), @"banners"))
        %init(Banners);

    if (IGTCanHook(UIPasteboard.class, @selector(setString:), @"clean links")
        && IGTCanHook(UIPasteboard.class, @selector(setURL:), @"clean links")) %init(Links);
}
