// Privacy page hooks: your own story and DM seen signals, typing, in-app banners, copied links.
#import "IGT.h"
#import <objc/message.h>
#import "Logic.h"

@interface IGMainStoryTrayDataSource : NSObject @end
@interface IGStoryTrayViewModel : NSObject @end
@interface IGStoryViewerViewModel : NSObject @end
@interface IGStoryViewerItemSeenReporter : NSObject
- (void)reportSeenItem:(id)item sectionController:(id)sectionController;
@end
@interface IGStoryViewerMessageSendService : NSObject @end
@interface IGDirectTypingStatusService : NSObject @end
@interface IGDirectThreadViewController : UIViewController @end
@interface IGDirectThreadLastSeenMessageTracker : NSObject
- (void)markLastMessageAsSeen;
@end
@interface IGDirectThreadViewFeatureManager : NSObject @end
@interface IGNotificationBar : NSObject @end

@protocol IGTPrivacyModels <NSObject>
@optional
- (id)userSession;
- (id)storySeenStateStore;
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
static BOOL IGTGetBool(id obj, SEL sel) { return [obj respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel); }

static NSString *IGTText(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

#pragma mark - Stories

// The story seen Instagram's reporter last tried to send (Regram and Sparkle gate this same call).
// The eye button, a like or a reply replays it to mark the story seen on purpose.
static __weak IGStoryViewerItemSeenReporter *gPendingReporter;
static __weak id gPendingReportItem, gPendingReportSection;
static BOOL gBypassSeenBlock;
// Media ids of held-back stories → when watched. Regram matches tray reels by their newest story (sortedItems →
// _mediaItem_mediaItem → mediaId) in a saved store, so the order survives relaunches; stories expire after 24 h.
static NSMutableDictionary<NSString *, NSNumber *> *gWatchedMedia;

static NSMutableDictionary *IGTWatchedMedia(void) {
    if (!gWatchedMedia) {
        NSDictionary *saved = [NSUserDefaults.standardUserDefaults objectForKey:@"grx.watchedStoryMedia"];
        gWatchedMedia = [NSMutableDictionary dictionary];
        double cutoff = NSDate.date.timeIntervalSince1970 - 24 * 3600;
        if ([saved isKindOfClass:NSDictionary.class])
            for (NSString *mediaId in saved)
                if ([saved[mediaId] isKindOfClass:NSNumber.class] && [saved[mediaId] doubleValue] > cutoff) gWatchedMedia[mediaId] = saved[mediaId];
    }
    return gWatchedMedia;
}
static void IGTSaveWatchedMedia(void) {
    [NSUserDefaults.standardUserDefaults setObject:IGTWatchedMedia() forKey:@"grx.watchedStoryMedia"];
}

static void IGTRememberStoryLocally(id media, NSString *reelPK);

void IGTMarkCurrentStorySeen(BOOL quiet) {
    IGStoryViewerItemSeenReporter *reporter = gPendingReporter;
    id item = gPendingReportItem;
    if (!reporter || !item) {
        IGTLog(@"mark seen: nothing held back");
        if (!quiet) IGTToast(@"Nothing to mark seen");
        return;
    }
    gBypassSeenBlock = YES;
    [reporter reportSeenItem:item sectionController:gPendingReportSection];
    gBypassSeenBlock = NO;
    gPendingReporter = nil;
    // Grey ring at once; Instagram's own state only catches up on the next tray refresh.
    id media = [item isKindOfClass:objc_getClass("IGMedia")] ? item : IGTGet(item, @selector(media));
    NSString *pk = IGTText(IGTSafeValue(IGTSafeValue(media, @"user"), @"pk"));
    IGTRememberStoryLocally(media, pk);
    NSString *mediaId = IGTText(IGTGet(media, @selector(mediaId)));
    if (mediaId) { [IGTWatchedMedia() removeObjectForKey:mediaId]; IGTSaveWatchedMedia(); }
    IGTLog(@"mark seen: reported");
    if (!quiet) IGTToast(@"Marked seen");
}

// The story on screen as an IGMedia (the item is either one or a wrapper exposing -media).
static id IGTCurrentStoryMedia(void) {
    id item = IGTGet(IGTActiveStoryViewer(), @selector(currentStoryItem));
    return [item isKindOfClass:objc_getClass("IGMedia")] ? item : IGTGet(item, @selector(media));
}

// Shows the story as watched on this phone only: Instagram's local seen-state store, which drives the tray rings.
static void IGTRememberStoryLocally(id media, NSString *reelPK) {
    id store = IGTGet(IGTFindUserSession(), @selector(storySeenStateStore));
    id date = IGTSafeValue(media, @"takenAtDate");
    if (!reelPK || ![date isKindOfClass:NSDate.class]
        || ![store respondsToSelector:@selector(setLatestSeenMediaDateFromLocalView:forReelPK:)]) return;
    NSDate *latest = IGTGet(store, @selector(reelToLatestSeenMediaDateMap))[reelPK];
    if ([latest isKindOfClass:NSDate.class] && [latest compare:date] != NSOrderedAscending) return; // never move back
    [store setLatestSeenMediaDateFromLocalView:date forReelPK:reelPK];
}

// Whether to keep this story's seen from Instagram; also remembers the owner for the Always Mark Seen list.
static BOOL IGTHoldStorySeen(id media) {
    if (!IGTFlag(@"noStorySeen") || gBypassSeenBlock) return NO;
    id user = IGTSafeValue(media, @"user");
    NSString *username = IGTText(IGTSafeValue(user, @"username"));
    IGTPrivacyRecentAdd(@"storyRecentOwners", username, username);
    if (username && IGTPrivacyList(@"storyAlwaysSeen")[username]) return NO;
    static BOOL logged;
    if (!logged) { logged = YES; IGTLog(@"story seen held back (first this launch)"); }
    NSString *mediaId = IGTText(IGTGet(media, @selector(mediaId)));
    if (mediaId && !IGTWatchedMedia()[mediaId]) {
        IGTWatchedMedia()[mediaId] = @(NSDate.date.timeIntervalSince1970);
        IGTSaveWatchedMedia();
    }
    return YES;
}

%group StorySeen
%hook IGStoryViewerItemSeenReporter
- (void)reportSeenItem:(id)item sectionController:(id)sectionController {
    id media = [item isKindOfClass:objc_getClass("IGMedia")] ? item : IGTGet(item, @selector(media));
    if (!IGTHoldStorySeen(media ?: IGTCurrentStoryMedia())) { gPendingReporter = nil; return %orig; }
    gPendingReporter = self;
    gPendingReportItem = item;
    gPendingReportSection = sectionController;
}
%end
%end

// A story item's media id: IGStoryMediaItem keeps its IGMedia in ivar _mediaItem_mediaItem (Regram's exact path).
static NSString *IGTStoryItemMediaId(id item) {
    id media = [item isKindOfClass:objc_getClass("IGMedia")] ? item : IGTIvar(item, "_mediaItem_mediaItem");
    return IGTText(IGTGet(media, @selector(mediaId)));
}

// The reel's newest story id, read like Regram's isReelSeen hook: sortedItems.lastObject.
static NSString *IGTTrayLastMediaId(id trayItem) {
    id items = IGTGet(trayItem, @selector(sortedItems));
    return IGTStoryItemMediaId([items isKindOfClass:NSArray.class] ? [items lastObject] : nil);
}

// Whether this tray reel's newest story was watched with its seen held back.
static BOOL IGTTrayReelWatched(id trayItem) {
    NSString *newest = IGTTrayLastMediaId(trayItem);
    return newest && IGTWatchedMedia()[newest];
}

// Watched-but-unseen reels show as seen in the tray only (grey ring), like Regram; nothing is sent to Instagram.
%group StoryTray
%hook IGStoryTrayViewModel
- (BOOL)isReelSeen {
    return %orig || (IGTFlag(@"noStorySeen") && !IGTGetBool(self, @selector(isCurrentUserReel)) && IGTTrayReelWatched(self));
}
%end

// Own reel first, then unseen, then seen (watched ones included), like Regram's allItemsForTrayUsingCachedValue: hook.
%hook IGMainStoryTrayDataSource
- (id)allItemsForTrayUsingCachedValue:(BOOL)cached {
    NSArray *items = %orig;
    if (!IGTWatchedMedia().count || ![items isKindOfClass:NSArray.class] || items.count < 2 || !IGTFlag(@"noStorySeen")) return items;
    NSMutableArray *sorted = [NSMutableArray arrayWithObject:items.firstObject], *seen = [NSMutableArray array];
    NSUInteger watched = 0;
    for (NSUInteger i = 1; i < items.count; i++) {
        watched += IGTTrayReelWatched(items[i]);
        [IGTGetBool(items[i], @selector(isReelSeen)) ? seen : sorted addObject:items[i]];
    }
    [sorted addObjectsFromArray:seen];
    // Logged when the count changes.
    static NSUInteger lastWatched = NSNotFound;
    if (watched != lastWatched) { lastWatched = watched; IGTLog(@"story tray: %lu watched shown as seen, %lu saved", (unsigned long)watched, (unsigned long)IGTWatchedMedia().count); }
    return sorted;
}
%end
%end

// Held-back stories still look unseen to Instagram, so it opens the reel at the oldest one again. From the story it
// picked, skip the ones watched here and stop at the first one not watched; all watched opens as Instagram chose.
// User reels only: highlights ("highlight:…") and the archive open where you tapped. Nothing is sent to Instagram.
static id IGTFirstUnwatchedItem(NSString *reelPK, NSArray *items, id start, BOOL isArchive) {
    if (!start || isArchive || !IGTFlag(@"noStorySeen") || !IGTWatchedMedia().count || ![items isKindOfClass:NSArray.class]
        || ![reelPK isKindOfClass:NSString.class] || [reelPK containsString:@":"]) return start;
    NSUInteger from = [items indexOfObject:start];
    if (from == NSNotFound) return start;
    NSUInteger i = IGTFirstUnwatched(from, items.count, [&](unsigned long k) {
        NSString *mediaId = IGTStoryItemMediaId(items[k]);
        return mediaId && IGTWatchedMedia()[mediaId] != nil;
    });
    if (i == from) return start;
    IGTLog(@"story start: skipped %lu watched", (unsigned long)(i - from));
    return items[i];
}

// The init sets _startingIndex to [items indexOfObject:startingItem]; Regram hooks this same init.
%group StoryStart
%hook IGStoryViewerViewModel
- (id)initWithReelPK:(NSString *)reelPK type:(long long)type owner:(id)owner replyConfig:(id)replyConfig items:(NSArray *)items
        startingItem:(id)startingItem openViewerListAtLaunch:(BOOL)openViewers itemFilterTimestamp:(id)filterDate
        unseenMediaIds:(id)unseenIds sourceToken:(id)sourceToken context:(id)context broadcasts:(id)broadcasts
        startingBroadcast:(id)startingBroadcast fetchable:(BOOL)fetchable isArchive:(BOOL)isArchive expiredMediaIDs:(id)expired
        currentUser:(id)currentUser reelTitle:(id)reelTitle reelCoverModel:(id)cover multiAuthorItems:(id)multiAuthor
        unitItemType:(unsigned long long)unitType shouldOpenHypeCommentsSheetAtLaunch:(BOOL)openHype storyDetails:(id)storyDetails
        adsDetails:(id)adsDetails userPKsToExcludeFromChaining:(id)excluded {
    return %orig(reelPK, type, owner, replyConfig, items, IGTFirstUnwatchedItem(reelPK, items, startingItem, isArchive), openViewers,
                 filterDate, unseenIds, sourceToken, context, broadcasts, startingBroadcast, fetchable, isArchive, expired, currentUser,
                 reelTitle, cover, multiAuthor, unitType, openHype, storyDetails, adsDetails, excluded);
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

static void IGTMarkChatSeen(void) {
    gBypassDMSeen = YES;
    [gPendingTracker markLastMessageAsSeen];
    gBypassDMSeen = NO;
}

%group ThreadView
%hook IGDirectThreadViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gThreadVC = self;
    IGTPrivacyRecentAdd(@"dmRecentChats", IGTThreadId(self), IGTThreadName(self));
    if (!IGTHoldDMSeen()) IGTMarkChatSeen(); // the tracker can run before this screen appears and hold an always-seen chat
}
%end
%end

%group DMSeen
%hook IGDirectThreadLastSeenMessageTracker
- (void)updateLastSeenMessage {
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
- (void)markLastMessageAsSeen {
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
- (void)markNewestMessageSeenAfterUpdateAwayFromBottomWithIsEnabled:(id)enabled isActiveAndNearBottom:(id)near {
    if (IGTHoldDMSeen()) { gPendingTracker = self; return; }
    %orig;
}
%end
%end

// 458's tracker also sends seen from Swift, past the hooks above; every seen still goes out through this service.
%group SeenSend
%hook IGDirectOutgoingUpdateService
- (id)sendMessageUpdate:(id)update messageId:(id)mid threadKey:(id)key originalMessageClientContext:(id)ctx sentDate:(id)date productType:(NSInteger)type foaS2SLogger:(id)a igdS2SLogger:(id)b isTAMMessage:(BOOL)tam isInstamadillo:(BOOL)im isInstamadilloTTLC:(BOOL)ttlc {
    if (IGTIvar(update, "_markSeen_type") && IGTHoldDMSeen()) return nil; // the tracker's caller drops the result
    id result = %orig;
    if (IGTIvar(update, "_reaction_operation") && IGTHoldDMSeen() && IGTFlag(@"dmSeenOnReact"))
        dispatch_async(dispatch_get_main_queue(), ^{ IGTMarkChatSeen(); });
    return result;
}
%end
%end

%group SeenOnSend
%hook IGDirectThreadViewFeatureManager
- (void)composerContentDidSendMessageWithContent:(id)content {
    %orig;
    if (IGTFlag(@"dmSeenOnSend")) IGTMarkChatSeen();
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
    Class reporter = objc_getClass("_TtC29IGStoryViewerItemSeenReporter29IGStoryViewerItemSeenReporter") ?: objc_getClass("IGStoryViewerItemSeenReporter");
    if (IGTCanHook(reporter, @selector(reportSeenItem:sectionController:), @"story seen"))
        %init(StorySeen, IGStoryViewerItemSeenReporter = reporter);
    Class tray = objc_getClass("_TtC25IGMainStoryTrayDataSource25IGMainStoryTrayDataSource");
    if (IGTCanHook(tray, @selector(allItemsForTrayUsingCachedValue:), @"story tray order")
        && IGTCanHook(objc_getClass("IGStoryTrayViewModel"), @selector(isReelSeen), @"story tray order")) %init(StoryTray, IGMainStoryTrayDataSource = tray, IGStoryTrayViewModel = objc_getClass("IGStoryTrayViewModel"));
    if (IGTCanHook(objc_getClass("IGStoryViewerViewModel"), @selector(initWithReelPK:type:owner:replyConfig:items:startingItem:openViewerListAtLaunch:itemFilterTimestamp:unseenMediaIds:sourceToken:context:broadcasts:startingBroadcast:fetchable:isArchive:expiredMediaIDs:currentUser:reelTitle:reelCoverModel:multiAuthorItems:unitItemType:shouldOpenHypeCommentsSheetAtLaunch:storyDetails:adsDetails:userPKsToExcludeFromChaining:), @"story start"))
        %init(StoryStart);
    Class reply = objc_getClass("_TtC31IGStoryViewerMessageSendService31IGStoryViewerMessageSendService");
    if (IGTCanHook(reply, @selector(sendMessageWithText:quickReaction:giphyModel:suggestedGiphy:storeSticker:sendAttributionEntryPoint:), @"story reply seen")
        && IGTCanHook(reply, @selector(sendVoiceMessageWithUrl:waveform:duration:aiVoiceEffectApplied:), @"story reply seen"))
        %init(StoryReply, IGStoryViewerMessageSendService = reply);

    Class tracker = objc_getClass("_TtC36IGDirectThreadLastSeenMessageTracker36IGDirectThreadLastSeenMessageTracker");
    if (IGTCanHook(tracker, @selector(updateLastSeenMessage), @"DM seen")
        && IGTCanHook(tracker, @selector(markLastMessageAsSeen), @"DM seen")
        && IGTCanHook(tracker, @selector(markNewestMessageSeenAfterUpdateAwayFromBottomWithIsEnabled:isActiveAndNearBottom:), @"DM seen")
        && IGTCanHook(objc_getClass("IGDirectThreadViewController"), @selector(viewDidAppear:), @"DM seen button")) {
        %init(DMSeen, IGDirectThreadLastSeenMessageTracker = tracker);
        %init(ThreadView);
        if (IGTCanHook(objc_getClass("IGDirectOutgoingUpdateService"), @selector(sendMessageUpdate:messageId:threadKey:originalMessageClientContext:sentDate:productType:foaS2SLogger:igdS2SLogger:isTAMMessage:isInstamadillo:isInstamadilloTTLC:), @"DM seen send"))
            %init(SeenSend);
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
