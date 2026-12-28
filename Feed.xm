// Feed clutter, ads, Meta AI, autoplay and downloads (feed posts and reels).
#import "IGT.h"
#import <objc/message.h>
#import <AVFoundation/AVFoundation.h>

@interface IGMainFeedListAdapterDataSource : NSObject @end
@interface IGSundialFeedAdHandler : NSObject @end
@interface IGSundialFeedDataSource : NSObject @end
@interface IGFeedItemTextMediaAccessor : NSObject @end
@interface IGExploreListKitDataSource : NSObject @end
@interface IGFeedMediaPlaybackEligibility : NSObject @end
@interface IGFeedItemMediaCell : UICollectionViewCell @end
@interface IGSundialViewerVerticalUFI : UIView @end
@interface IGHomeFeedHeaderViewController : UIViewController @end
@interface IGUFIButtonBarView : UIView @end
@interface IGUFIInteractionCountsView : UIView @end
@interface IGVideoPlayerFullScreenHintOverlay : NSObject @end
@interface IGVideoView : UIView // Swift _TtC11IGVideoView11IGVideoView, looked up by name
- (void)pausePlaybackWith:(NSInteger)reason;
- (void)startPlaybackWith:(NSInteger)reason;
@end
@interface IGStoryAdsResponseParser : NSObject @end
@interface IGSundialAdsResponseParser : NSObject @end
@interface IGAdRequestPaginationHandler : NSObject @end
@interface IGContextualFeedViewController : UIViewController @end
@interface IGChainingFeedViewController : UIViewController @end

static const NSInteger kDownloadButtonTag = 0x16C0;
static char kReelMediaKey, kReelGestureKey;

static BOOL IGTNameHas(id o, NSString *part) {
    return [NSStringFromClass([o class]) rangeOfString:part].location != NSNotFound;
}

// An Explore object is a media or a grid item wrapping one (-model); 458 feed ads are IGAdItem/IGAdFeedItemWrapper, not IGMedia.
static BOOL IGTIsSponsored(id o) {
    if ([o respondsToSelector:@selector(isSponsored)] && [o isSponsored]) return YES;
    if ([o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]) return YES;
    id model = [o respondsToSelector:@selector(model)] ? [o performSelector:@selector(model)] : nil;
    return model && model != o && IGTIsSponsored(model);
}

// The suggested-accounts carousel (IGHScrollAYMFModel) is also used for "friends on Facebook"; its type fields say so.
// 458 also sends a "Facebook · People you follow on Instagram" carousel as a Bloks unit with a "fifu_…" netego type
// (RyukGram drops IGBloksFeedUnitModel with netegoStringType "fifu_netego" the same way).
static BOOL IGTIsFacebookUnit(id o) {
    Class bloks = objc_getClass("IGBloksFeedUnitModel");
    if (bloks && [o isKindOfClass:bloks]) {
        id type = IGTObjGetter(o, @selector(netegoStringType));
        return [type isKindOfClass:NSString.class] && [type hasPrefix:@"fifu"];
    }
    if (!IGTNameHas(o, @"AYMF")) return NO;
    for (NSString *key in @[@"netegoType", @"rankingAlgorithm", @"icon", @"title"]) {
        id v = nil;
        @try { v = [o valueForKey:key]; } @catch (NSException *e) {} // key not on this model in this Instagram version
        NSString *t = [v isKindOfClass:NSString.class] ? [v lowercaseString] : nil;
        if ([t containsString:@"facebook"] || [t containsString:@"fb_"] || [t containsString:@"xapp"]) return YES;
    }
    return NO;
}

// shortcut: suggested users and Threads units are matched by class name; confirm the names with
// "Log screen changes" on (it lists each feed object type once) and tighten these rules.
static BOOL IGTHideFeedObject(id o) {
    if (IGTHideAds(@"hideSponsoredFeed") && IGTIsSponsored(o)) return YES;
    if (IGTFlag(@"hideSuggestedUsers") && (IGTNameHas(o, @"SuggestedUser") || IGTNameHas(o, @"AYMF"))) return YES;
    if (IGTFlag(@"hideFacebookSuggestions") && IGTIsFacebookUnit(o)) return YES;
    if (IGTFlag(@"hideFeedYourAlgo") && IGTNameHas(o, @"YourAlgo")) return YES;
    if (IGTFlag(@"hideSurveys") && IGTNameHas(o, @"Survey")) return YES;
    if (IGTFlag(@"hideThreadsPosts") && (IGTNameHas(o, @"Threads") || [NSStringFromClass([o class]) hasPrefix:@"BCN"])) return YES;
    return NO;
}

%group FeedFilter
%hook IGMainFeedListAdapterDataSource
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (![objects isKindOfClass:NSArray.class]) return objects;
    if (IGTFlag(@"debugLogging")) {
        static NSMutableSet *logged;
        if (!logged) logged = [NSMutableSet set];
        for (id o in objects) {
            NSString *name = NSStringFromClass([o class]);
            if (![logged containsObject:name]) { [logged addObject:name]; IGTLog(@"feed object type: %@", name); }
        }
    }
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTHideFeedObject(o);
    }]];
}
%end
%end

%group ExploreAds
%hook IGExploreListKitDataSource
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTHideAds(@"hideExploreAds") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTIsSponsored(o);
    }]];
}
%end
%end

// The "Suggested for you" accounts card between reels. Sparkle (458, general_hide_suggested_users_reels) filters this
// list the same way: drops IGSuggestedUserInReelsModel and IGHScrollAYMFModel items.
%group ReelsSuggestedUsers
%hook IGSundialFeedDataSource
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTFlag(@"hideReelsSuggestedUsers") || ![objects isKindOfClass:NSArray.class]) return objects;
    Class reels = objc_getClass("IGSuggestedUserInReelsModel"), aymf = objc_getClass("IGHScrollAYMFModel");
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !((reels && [o isKindOfClass:reels]) || (aymf && [o isKindOfClass:aymf]));
    }]];
}
%end
%end

%group ReelsAds
%hook IGSundialFeedAdHandler
- (BOOL)_isAdsFree {
    if (IGTHideAds(@"hideReelsAds")) return YES; // Instagram's own ad-free path
    return %orig;
}
%end
%end

// Ads stopped at the source, so ads from a cache or a resumed session can't slip past the list filters.
// Sparkle (built for 458) empties the ad parsers; Regram stops the ad requests (458 moved that check here).
%group AdSources
%hook IGStoryAdsResponseParser
- (id)parsedObjectFromResponse:(id)response {
    return IGTHideAds(@"hideStoryAds") ? nil : %orig;
}
%end
%hook IGSundialAdsResponseParser
- (id)parsedObjectFromResponse:(id)response {
    return IGTHideAds(@"hideReelsAds") ? nil : %orig;
}
%end
%hook IGAdRequestPaginationHandler
- (BOOL)_canFetchAdsForStoriesAdRequestWithAdRequestExtraInfo:(id)info paginationInfo:(id)page isHeadload:(BOOL)head isPrefetch:(BOOL)prefetch {
    return IGTHideAds(@"hideStoryAds") ? NO : %orig;
}
- (BOOL)_canFetchAdsForSundialAdRequestWithIsHeadload:(BOOL)head allItems:(id)items seedItemId:(id)seed containerModule:(id)module
    allowReusingOrganicItemsForFetchingAds:(BOOL)reuse adRequestExtraInfo:(id)info adRequestType:(NSInteger)type hostMediaId:(id)host {
    return IGTHideAds(@"hideReelsAds") ? NO : %orig;
}
%end
%end

// Feeds opened from a post, profile or Explore (Sparkle filters these too).
%group OtherFeedAds
%hook IGContextualFeedViewController
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTHideAds(@"hideSponsoredFeed") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) { return !IGTIsSponsored(o); }]];
}
%end
%hook IGChainingFeedViewController
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTHideAds(@"hideSponsoredFeed") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) { return !IGTIsSponsored(o); }]];
}
%end
%end

%group MetaAI
%hook IGFeedItemTextMediaAccessor
- (BOOL)isEligibleForMetaAIContextualEntrypoint {
    if (IGTFlag(@"hideMetaAI")) return NO;
    return %orig;
}
%end
%end

%group Autoplay
%hook IGFeedMediaPlaybackEligibility
- (BOOL)isMediaEligibleForPlayback:(id)media mediaMap:(id)map withSubItem:(id)item {
    return IGTFlag(@"disableFeedAutoplay") ? NO : %orig;
}
%end
%end

#pragma mark - Action button

// The post's UFI cell (like/comment/repost bar) lives in the same list section as its media cell.
static UIView *IGTUFICellFor(UIView *mediaCell) {
    UIView *v = mediaCell.superview;
    while (v && ![v isKindOfClass:UICollectionView.class]) v = v.superview;
    UICollectionView *cv = (UICollectionView *)v;
    NSIndexPath *ip = [cv indexPathForCell:(UICollectionViewCell *)mediaCell];
    if (!ip) return nil;
    for (UICollectionViewCell *c in cv.visibleCells)
        if ([NSStringFromClass(c.class) isEqualToString:@"IGFeedItemUFICell"] && [cv indexPathForCell:c].section == ip.section) return c;
    return nil;
}

static void IGTRepostPost(UIView *mediaCell) {
    UIView *ufi = IGTUFICellFor(mediaCell);
    SEL tap = @selector(UFIButtonBarDidTapOnRepost:);
    if (![ufi respondsToSelector:tap]) { IGTToast(@"Scroll down to the post's buttons, then try again"); return; }
    ((void (*)(id, SEL, id))objc_msgSend)(ufi, tap, IGTIvar(ufi, "_ufiButtonBarView")); // goes through the repost confirmation
}

// Instagram's video views (IGVideoView) on screen under `v`; RyukGram pauses feed videos through these too.
// Off-screen carousel pages are left out, so resuming never starts one of them.
static void IGTOnScreenVideoViews(UIView *v, Class cls, NSMutableArray<IGVideoView *> *out) {
    if (v.hidden || !v.window) return;
    if ([v isKindOfClass:cls] && CGRectIntersectsRect([v convertRect:v.bounds toView:nil], v.window.bounds)) [out addObject:(IGVideoView *)v];
    for (UIView *s in v.subviews) IGTOnScreenVideoViews(s, cls, out);
}

// The post's own video would play on under the system player: paused (reason 0, like RyukGram) until it closes.
static void IGTPlayFeedVideo(UIView *mediaCell, NSURL *url) {
    NSMutableArray<IGVideoView *> *paused = [NSMutableArray array];
    Class cls = objc_getClass("_TtC11IGVideoView11IGVideoView");
    if (cls && [cls instancesRespondToSelector:@selector(pausePlaybackWith:)] && [cls instancesRespondToSelector:@selector(startPlaybackWith:)])
        IGTOnScreenVideoViews(mediaCell, cls, paused);
    if (!paused.count) IGTLog(@"feed player: no IGVideoView to pause in %@", [mediaCell class]);
    for (IGVideoView *v in paused) [v pausePlaybackWith:0];
    // With autoplay on, the held video was playing; with it off there's no telling, so it stays paused.
    BOOL resume = !IGTFlag(@"disableFeedAutoplay");
    IGTPlayVideo(url, ^{
        if (resume) for (IGVideoView *v in paused) if (v.window) [v startPlaybackWith:0];
    });
}

// Full screen view of the carousel item on screen (the UFI's page dots say which one).
// videoOnly: photos do nothing (holding a post); the post menu's Expand opens them too.
static void IGTExpandPost(UIView *mediaCell, BOOL videoOnly) {
    id<IGTMediaLike> media = IGTIvar(mediaCell, "_post");
    NSArray *items = [media respondsToSelector:@selector(items)] && [media.items isKindOfClass:NSArray.class] && [media.items count] ? media.items : nil;
    id<IGTMediaLike> item = media;
    if (items) {
        UIView *ufi = IGTUFICellFor(mediaCell);
        NSInteger page = [ufi respondsToSelector:@selector(pageControlCurrentPage)]
            ? ((NSInteger (*)(id, SEL))objc_msgSend)(ufi, @selector(pageControlCurrentPage)) : 0;
        item = items[MAX(0, MIN(page, (NSInteger)items.count - 1))];
    }
    id video = [item respondsToSelector:@selector(video)] ? item.video : nil;
    NSURL *url = video ? IGTPlayableVideoURL(video) : nil;
    if (url) { IGTPlayFeedVideo(mediaCell, url); return; }
    if (videoOnly) {
        if (video || !media) { IGTLog(@"feed player: no video URL (%@, media %@)", [mediaCell class], [(id)media class]); IGTToast(@"Can't open this video"); }
        return;
    }
    UIImage *shown = [mediaCell respondsToSelector:@selector(mediaCellCurrentlyDisplayedImage)]
        ? ((id (*)(id, SEL))objc_msgSend)(mediaCell, @selector(mediaCellCurrentlyDisplayedImage)) : nil;
    id photo = [item respondsToSelector:@selector(photo)] ? item.photo : nil;
    id photoURL = [photo respondsToSelector:@selector(imageURLForWidth:)] ? [photo imageURLForWidth:10000] : nil;
    if ([photoURL isKindOfClass:NSString.class]) photoURL = [NSURL URLWithString:photoURL];
    if (![photoURL isKindOfClass:NSURL.class]) { if ([shown isKindOfClass:UIImage.class]) IGTShowImage(shown); return; }
    [[NSURLSession.sharedSession dataTaskWithURL:photoURL completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *full = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (full) IGTShowImage(full);
            else if ([shown isKindOfClass:UIImage.class]) IGTShowImage(shown);
            else IGTToast(@"Couldn't load the photo");
        });
    }] resume];
}

static NSString *IGTCaptionText(id media) {
    id caption = IGTSafeValue(media, @"computedCaption") ?: IGTSafeValue(media, @"caption");
    id text = [caption isKindOfClass:NSString.class] ? caption : IGTSafeValue(caption, @"text");
    return [text isKindOfClass:NSString.class] ? text : nil;
}

static void IGTCopyCaption(UIView *mediaCell) {
    NSString *text = IGTCaptionText(IGTIvar(mediaCell, "_post"));
    if (!text.length) { IGTToast(@"This post has no caption"); return; }
    UIPasteboard.generalPasteboard.string = text;
    IGTToast(@"Caption copied");
}

// A single video (feed reel): its pill only asks to download, the menu's other rows exist elsewhere.
static BOOL IGTIsFeedVideo(UIView *cell) {
    id<IGTMediaLike> media = IGTIvar(cell, "_post");
    BOOL carousel = [media respondsToSelector:@selector(items)] && [media.items isKindOfClass:NSArray.class] && [media.items count];
    return !carousel && [media respondsToSelector:@selector(video)] && media.video != nil;
}

// The video's mute pill (IGDSMediaPill), found through the -audioIndicator getter of the video view inside the cell.
static UIView *IGTFindMuteIndicator(UIView *v) {
    id indicator = IGTObjGetter(v, @selector(audioIndicator));
    if ([indicator isKindOfClass:UIView.class] && [(UIView *)indicator superview]) return indicator;
    for (UIView *sub in v.subviews) if ((indicator = IGTFindMuteIndicator(sub))) return indicator;
    return nil;
}

static void IGTRunPostAction(NSString *action, UIView *cell) {
    if (!cell) return;
    if ([action isEqualToString:@"download"]) IGTDownloadMedia(IGTIvar(cell, "_post"));
    else if ([action isEqualToString:@"repost"]) IGTRepostPost(cell);
    else if ([action isEqualToString:@"expand"]) IGTExpandPost(cell, NO);
    else if ([action isEqualToString:@"caption"]) IGTCopyCaption(cell);
}

static NSArray<UIMenuElement *> *IGTPostMenuItems(UIView *cell) {
    NSArray *rows = @[@[@"actionMenuDownload", @"download", @"Download", @"arrow.down.circle"],
                      @[@"actionMenuRepost", @"repost", @"Repost", @"arrow.2.squarepath"],
                      @[@"actionMenuExpand", @"expand", @"Expand", @"arrow.up.left.and.arrow.down.right"],
                      @[@"actionMenuCaption", @"caption", @"Copy Caption", @"doc.on.doc"]];
    NSMutableArray *actions = [NSMutableArray array];
    __weak UIView *weakCell = cell;
    for (NSArray *r in rows) {
        if (!IGTFlag(r[0])) continue;
        [actions addObject:[UIAction actionWithTitle:r[2] image:[UIImage systemImageNamed:r[3]] identifier:nil
                                             handler:^(UIAction *a) { IGTRunPostAction(r[1], weakCell); }]];
    }
    NSDate *date = IGTSafeValue(IGTIvar(cell, "_post"), @"takenAtDate");
    if (IGTFlag(@"actionMenuDate") && [date isKindOfClass:NSDate.class]) {
        NSString *when = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterLongStyle timeStyle:NSDateFormatterShortStyle];
        UIAction *dateRow = [UIAction actionWithTitle:when image:[UIImage systemImageNamed:@"calendar"] identifier:nil handler:^(UIAction *a) {}];
        dateRow.attributes = UIMenuElementAttributesDisabled;
        [actions insertObject:dateRow atIndex:0];
    }
    return actions;
}

static char kHoldExpandKey, kHoldFiredKey;
static CFTimeInterval gLastHoldOpen;

@interface IGModernFeedVideoCell : UICollectionViewCell @end
@interface IGVideoPlayerOverlayContainerView : UIView @end
static Class gModernVideoCell; // _TtC21IGModernFeedVideoCell21IGModernFeedVideoCell

// 460 feed videos pause on touch-down and play again on lift (the overlay's "duration-aware tap"). That press
// starts first, so UIKit fails every other hold on the touch: GRx's hold is allowed to run alongside it.
@interface IGTHoldDelegate : NSObject <UIGestureRecognizerDelegate> @end
@implementation IGTHoldDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
@end
static IGTHoldDelegate *gHoldDelegate; // gesture delegates are weak

// Resets the video's own gestures still on this touch, so lifting the finger doesn't play or tap it under the player.
static void IGTResetOtherGestures(UIView *v, UIGestureRecognizer *keep) {
    for (UIGestureRecognizer *g in v.gestureRecognizers)
        if (g != keep && g.enabled) { g.enabled = NO; g.enabled = YES; }
    for (UIView *sub in v.subviews) IGTResetOtherGestures(sub, keep);
}

// A hold on a feed post: GRx's own gesture or one of Instagram's hold callbacks, whichever fires first.
static void IGTHoldToOpen(UIView *cell, UIGestureRecognizer *gesture) {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gLastHoldOpen < 1) return; // several can report the same hold
    gLastHoldOpen = now;
    if (gModernVideoCell && [cell isKindOfClass:gModernVideoCell]) IGTResetOtherGestures(cell, gesture); // before the pause
    IGTExpandPost(cell, YES);
}


%group FeedDownload
%hook IGFeedItemMediaCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (IGTFlag(@"holdToExpand") && !objc_getAssociatedObject(cell, &kHoldExpandKey)) {
        __weak UIView *weakCell = cell;
        IGTBlockTarget *target = [IGTBlockTarget new];
        target.block = ^(UILongPressGestureRecognizer *g) {
            if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"holdToExpand") || !weakCell) return;
            IGTHoldToOpen(weakCell, g);
        };
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
        press.delegate = gHoldDelegate;
        [cell addGestureRecognizer:press];
        objc_setAssociatedObject(cell, &kHoldExpandKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIButton *button = (UIButton *)[self.contentView viewWithTag:kDownloadButtonTag];
    if (!IGTFlag(@"downloadButton")) { button.hidden = YES; return; }
    if (!button) {
        __weak UIView *weakCell = cell;
        button = IGTPillButton(@"Post actions", ^{
            if (!weakCell) return;
            if (IGTIsFeedVideo(weakCell)) { // IGTDownloadMedia asks by itself when Confirm Downloads is on
                void (^go)(void) = ^{ IGTDownloadMedia(IGTIvar(weakCell, "_post")); };
                if (IGTFlag(@"confirmDownloads")) go(); else IGTConfirm(@"Download this reel?", @"Download", go);
                return;
            }
            NSString *tap = IGTString(@"actionButtonTap");
            if (![tap isEqualToString:@"menu"]) IGTRunPostAction(tap, weakCell);
        });
        button.tag = kDownloadButtonTag;
        // Built on each tap, so it follows the current settings and post.
        button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
            done(weakCell && !IGTIsFeedVideo(weakCell) ? IGTPostMenuItems(weakCell) : @[]);
        }]]];
        [self.contentView addSubview:button];
    }
    button.showsMenuAsPrimaryAction = [IGTString(@"actionButtonTap") isEqualToString:@"menu"] && !IGTIsFeedVideo(cell);
    button.hidden = NO;
    // Every post type sits bottom-right: 458 draws the header over photos and videos alike (full-bleed), so the
    // top-left is the avatar. Centered just above Instagram's mute pill when one shows in this cell, else where it would sit.
    CGRect bounds = self.contentView.bounds;
    CGRect frame = CGRectMake(CGRectGetMaxX(bounds) - 12 - 36, CGRectGetMaxY(bounds) - 12 - 28 - 6 - 36, 36, 36); // shortcut: assumes a ~28pt mute pill 12pt from the corner
    UIView *mute = IGTFindMuteIndicator(self.contentView);
    CGRect m = mute ? [mute.superview convertRect:mute.frame toView:self.contentView] : CGRectZero;
    if (!CGRectIsEmpty(m) && CGRectContainsRect(bounds, m)) { // skips a carousel page's pill that is off screen
        frame.origin.x = MIN(MAX(CGRectGetMidX(m) - 18, 0), CGRectGetMaxX(bounds) - 36);
        frame.origin.y = MAX(CGRectGetMinY(m) - 6 - 36, 0);
    }
    button.frame = frame;
    [self.contentView bringSubviewToFront:button];
}
%end
%end

// 458 hands the UFI only a GraphQL fragment (no video URLs). Search the reel's cell for a view whose
// -media has a video/photo, or whose -video is an IGVideo (the view then stands in for the media).
static id IGTFindReelMedia(UIView *v, NSMutableArray *seen) {
    id m = IGTObjGetter(v, @selector(media)), vid = IGTObjGetter(v, @selector(video));
    if (m || vid) [seen addObject:[NSString stringWithFormat:@"%@(media=%@ video=%@)", [v class], [m class], [vid class]]];
    if ([m respondsToSelector:@selector(video)] || [m respondsToSelector:@selector(photo)]) return m;
    if ([vid respondsToSelector:@selector(videoVersions)] || [vid respondsToSelector:@selector(videoURLForCurrentNetworkConditions)]) return v;
    for (UIView *s in v.subviews) if ((m = IGTFindReelMedia(s, seen))) return m;
    return nil;
}

// Swift stored properties have no type encoding, so IGTIvar skips them; these two are plain object pointers.
static id IGTSwiftObjectIvar(id obj, const char *name) {
    Ivar iv = obj ? class_getInstanceVariable(object_getClass(obj), name) : NULL;
    return iv ? object_getIvar(obj, iv) : nil;
}

// 458: the reel cell knows its media pk and session; the session's media map holds the full IGMedia.
static id IGTReelMediaFromCell(UIView *cell) {
    if (![NSStringFromClass([cell class]) isEqualToString:@"IGSundialViewerVideoCell"]) return nil; // ivar types known only here
    id session = IGTSwiftObjectIvar(cell, "userSession"); // IGUserSession?
    id map = IGTObjGetter(session, @selector(mediaMap));
    if (!map) return nil;
    id pk = IGTObjGetter(cell, @selector(mediaPk));
    id media = pk && [map respondsToSelector:@selector(existingObjectWithPK:)]
        ? ((id (*)(id, SEL, id))objc_msgSend)(map, @selector(existingObjectWithPK:), pk) : nil;
    id fragment = IGTSwiftObjectIvar(cell, "videoAccess"); // IGSundialViewerVideoCellConfigureFragmentAnyModel?
    if (!media && [fragment respondsToSelector:@selector(asIGMediaWithObjectMap:)])
        media = ((id (*)(id, SEL, id))objc_msgSend)(fragment, @selector(asIGMediaWithObjectMap:), map);
    IGTLog(@"reel cell: pk %@, media map %@, media %@", pk, [map class], [media class]);
    return media;
}

id IGTReelMedia(UIView *ufi) {
    UIView *root = ufi;
    while (root.superview && ![root isKindOfClass:UICollectionViewCell.class]) root = root.superview;
    id m = IGTReelMediaFromCell(root);
    if (m) return m;
    NSMutableArray *seen = [NSMutableArray array];
    if ((m = IGTFindReelMedia(root, seen))) return m;
    IGTLog(@"reel media not found under %@; candidates: %@", [root class], seen.count ? [seen componentsJoinedByString:@", "] : @"none");
    return objc_getAssociatedObject(ufi, &kReelMediaKey);
}

// The UFI often fades in after its last layout, so visibility is refreshed on alpha/hidden changes too.
static void IGTUpdateReelPill(UIView *ufi) {
    UIButton *pill = objc_getAssociatedObject(ufi, &kReelGestureKey);
    pill.hidden = !IGTFlag(@"downloadButton") || IGTFlag(@"reelActionButton") || ufi.hidden || ufi.alpha < 0.05;
}

%group ReelDownload
%hook IGSundialViewerVerticalUFI
- (void)setAlpha:(CGFloat)alpha { %orig; IGTUpdateReelPill((UIView *)self); }
- (void)setHidden:(BOOL)hidden { %orig; IGTUpdateReelPill((UIView *)self); }
// Instagram moves the column without a layout pass (e.g. when the "Not interested" bar shows or goes).
- (void)setFrame:(CGRect)frame { %orig; IGTPlacePillAboveUFI((UIView *)self, objc_getAssociatedObject(self, &kReelGestureKey), 6); }
- (void)setCenter:(CGPoint)center { %orig; IGTPlacePillAboveUFI((UIView *)self, objc_getAssociatedObject(self, &kReelGestureKey), 6); }

- (void)configureWithMedia:(id)media interactionCountVisibilityHelper:(id)helper {
    %orig;
    objc_setAssociatedObject(self, &kReelMediaKey, media, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 458 configures reels through the view model instead; its mediaAccess is the reel's media.
- (void)configureWithViewModel:(id)viewModel {
    %orig;
    id media = IGTSafeValue(viewModel, @"mediaAccess");
    if (media) objc_setAssociatedObject(self, &kReelMediaKey, media, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Pill just above the like/comment/share column; tap downloads this reel.
- (void)layoutSubviews {
    %orig;
    UIView *ufi = (UIView *)self;
    UIView *container = ufi.superview;
    if (!container) return;
    UIButton *pill = objc_getAssociatedObject(ufi, &kReelGestureKey);
    if (!pill) {
        __weak UIView *weakUFI = ufi;
        pill = IGTPillButton(@"Download reel", ^{
            if (weakUFI) IGTDownloadMedia(IGTReelMedia(weakUFI));
        });
        objc_setAssociatedObject(ufi, &kReelGestureKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (pill.superview != container) [container addSubview:pill];
    IGTUpdateReelPill(ufi);
    IGTPlacePillAboveUFI(ufi, pill, 6);
    [container bringSubviewToFront:pill];
}
%end
%end

#pragma mark - GRx button in the home feed header

static const NSInteger kHeaderButtonTag = 0x16C1;

// Opens GRx settings straight on one of its screens (Back leads to the GRx menu).
static void IGTOpenSettingsOn(void (^push)(UINavigationController *nav)) {
    IGTUnlockSettings(^{ // with Lock Settings on, the screen only opens after Face ID
        IGTOpenSettings();
        UIViewController *top = IGTTopViewController();
        if ([top isKindOfClass:UINavigationController.class]) push((UINavigationController *)top);
    });
}

static NSArray<UIMenuElement *> *IGTHeaderMenuItems(void) {
    NSMutableArray *items = [NSMutableArray array];
    if (IGTFlag(@"headerMenuAnalyzer"))
        [items addObject:[UIAction actionWithTitle:@"Profile Analyzer" image:[UIImage systemImageNamed:@"person.crop.rectangle"]
                                        identifier:nil handler:^(UIAction *a) {
            IGTOpenSettingsOn(^(UINavigationController *nav) { [nav pushViewController:IGTProfileAnalyzerViewController() animated:NO]; });
        }]];
    if (IGTFlag(@"headerMenuDownloads"))
        [items addObject:[UIAction actionWithTitle:@"Downloads" image:[UIImage systemImageNamed:@"arrow.down.circle"]
                                        identifier:nil handler:^(UIAction *a) {
            IGTOpenSettingsOn(^(UINavigationController *nav) {
                [nav pushViewController:IGTPageViewController(@"Downloads", ^{ return IGTDownloadsPage(); }) animated:NO];
            });
        }]];
    if (IGTFlag(@"headerMenuSettings"))
        [items addObject:[UIAction actionWithTitle:@"Settings" image:IGTPillImage() identifier:nil
                                           handler:^(UIAction *a) { IGTOpenSettings(); }]];
    return items;
}

// Sits right of Instagram's + button and follows it through Instagram's own layout via constraints.
static void IGTUpdateHeaderButton(UIViewController *vc) {
    UIView *header = IGTSafeValue(vc, @"headerView");
    UIView *create = IGTSafeValue(header, @"createButton");
    UIButton *button = (UIButton *)[header viewWithTag:kHeaderButtonTag];
    BOOL want = IGTFlag(@"headerButton") && ![IGTSafeValue(vc, @"isInNonHomeFeed") boolValue];
    if (!want || !create.superview) { button.hidden = YES; return; }
    if (!button || button.superview != create.superview) {
        [button removeFromSuperview];
        button = IGTPillButton(@"GRx", ^{
            if (![IGTString(@"headerButtonTap") isEqualToString:@"menu"]) IGTOpenSettings();
        });
        button.tag = kHeaderButtonTag;
        button.layer.shadowOpacity = 0;
        button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
            done(IGTHeaderMenuItems());
        }]]];
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [create.superview addSubview:button];
        [NSLayoutConstraint activateConstraints:@[
            [button.leadingAnchor constraintEqualToAnchor:create.trailingAnchor constant:4],
            [button.centerYAnchor constraintEqualToAnchor:create.centerYAnchor],
            [button.widthAnchor constraintEqualToConstant:36],
            [button.heightAnchor constraintEqualToConstant:36],
        ]];
    }
    button.tintColor = create.tintColor ?: UIColor.labelColor;
    button.showsMenuAsPrimaryAction = [IGTString(@"headerButtonTap") isEqualToString:@"menu"];
    button.hidden = NO;
    button.alpha = create.alpha;
}

%group HeaderButton
%hook IGHomeFeedHeaderViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    IGTUpdateHeaderButton((UIViewController *)self);
}
- (void)updateHeaderButtonsAlpha:(CGFloat)alpha animated:(BOOL)animated {
    %orig;
    IGTUpdateHeaderButton((UIViewController *)self);
}
%end
%end

#pragma mark - Post buttons (hide, or hide the count)

static char kHiddenByGRxKey;

static void IGTSetHiddenByGRx(UIView *v, BOOL hide) {
    if (![v isKindOfClass:UIView.class]) return;
    if (hide) { v.hidden = YES; objc_setAssociatedObject(v, &kHiddenByGRxKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    else if (objc_getAssociatedObject(v, &kHiddenByGRxKey)) { v.hidden = NO; objc_setAssociatedObject(v, &kHiddenByGRxKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}

// Each row: setting, the button-with-count view (inline counts bar), the plain button getter (older bar).
static void IGTApplyPostButtons(UIView *bar) {
    NSArray *rows = @[@[@"postLikeButton", @"_likesView", @"likeButton"], @[@"postCommentButton", @"_commentsView", @"commentButton"],
                      @[@"postRepostButton", @"_repostView", @"repostButton"], @[@"postSendButton", @"_sendView", @"sendButton"],
                      @[@"postSaveButton", @"_saveButton", @"saveButton"]];
    for (NSArray *r in rows) {
        NSString *state = IGTString(r[0]);
        UIView *withCount = IGTIvar(bar, [r[1] UTF8String]);
        UIView *v = withCount ?: IGTSafeValue(bar, r[2]);
        IGTSetHiddenByGRx(v, [state isEqualToString:@"hide"]);
        if (withCount) IGTSetHiddenByGRx(IGTIvar(withCount, "_countButton"), [state isEqualToString:@"count"]);
        if ([r[0] isEqualToString:@"postLikeButton"]) IGTSetHiddenByGRx(IGTSafeValue(bar, @"likeCountView"), ![state isEqualToString:@"show"]);
    }
}

%group PostButtons
%hook IGUFIButtonBarView
- (void)layoutSubviews { %orig; IGTApplyPostButtons((UIView *)self); }
%end
%hook IGUFIInteractionCountsView
- (void)layoutSubviews { %orig; IGTApplyPostButtons((UIView *)self); }
%end
%end

#pragma mark - Full screen hint over feed reels

%group FullScreenHint
%hook IGVideoPlayerFullScreenHintOverlay
- (void)layoutOverlayViews {
    %orig;
    UIView *overlay = IGTSwiftObjectIvar(self, "overlayView");
    if ([overlay isKindOfClass:UIView.class]) IGTSetHiddenByGRx(overlay, IGTFlag(@"hideFullScreenHint"));
}
%end
%end

// 460 feed videos (IGModernFeedVideoCell) take a hold themselves and pause; when theirs wins over GRx's gesture,
// their hold callback opens the player instead, once per press.
%group FeedVideoHold
%hook IGModernFeedVideoCell
- (void)videoPlayerOverlayControllerDidLongPress:(id)controller gestureRecognizer:(UIGestureRecognizer *)gesture {
    if (!IGTFlag(@"holdToExpand")) { %orig; return; }
    BOOL isGesture = [gesture isKindOfClass:UIGestureRecognizer.class];
    UIGestureRecognizerState state = isGesture ? gesture.state : UIGestureRecognizerStateBegan;
    BOOL over = state == UIGestureRecognizerStateEnded || state == UIGestureRecognizerStateCancelled || state == UIGestureRecognizerStateFailed;
    if (!(isGesture && objc_getAssociatedObject(gesture, &kHoldFiredKey)) && state != UIGestureRecognizerStateCancelled
        && state != UIGestureRecognizerStateFailed)
        IGTHoldToOpen((UIView *)self, isGesture ? gesture : nil);
    if (isGesture) objc_setAssociatedObject(gesture, &kHoldFiredKey, over ? nil : @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

// The overlay's own hold, at its source: inside a feed post it opens the player rather than reaching Instagram.
%group FeedOverlayHold
%hook IGVideoPlayerOverlayContainerView
- (void)handleLongPressGesture:(UIGestureRecognizer *)gesture {
    UIView *cell = self;
    Class mediaCell = objc_getClass("IGFeedItemMediaCell");
    while (cell && ![cell isKindOfClass:mediaCell]) cell = cell.superview;
    if (!cell || !IGTFlag(@"holdToExpand")) { %orig; return; }
    if (![gesture isKindOfClass:UIGestureRecognizer.class] || gesture.state == UIGestureRecognizerStateBegan)
        IGTHoldToOpen(cell, [gesture isKindOfClass:UIGestureRecognizer.class] ? gesture : nil);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    gHoldDelegate = [IGTHoldDelegate new];
    Class feedVideo = objc_getClass("_TtC21IGModernFeedVideoCell21IGModernFeedVideoCell");
    gModernVideoCell = feedVideo;
    Class overlay = objc_getClass("_TtC25IGModernFeedVideoOverlays33IGVideoPlayerOverlayContainerView");
    if (IGTCanHook(overlay, @selector(handleLongPressGesture:), @"hold feed video"))
        %init(FeedOverlayHold, IGVideoPlayerOverlayContainerView = overlay);
    if (IGTCanHook(feedVideo, @selector(videoPlayerOverlayControllerDidLongPress:gestureRecognizer:), @"hold feed video"))
        %init(FeedVideoHold, IGModernFeedVideoCell = feedVideo);
    if (IGTCanHook(objc_getClass("IGMainFeedListAdapterDataSource"), @selector(objectsForListAdapter:), @"feed filter"))
        %init(FeedFilter);
    Class explore = objc_getClass("_TtC28IGExploreViewControllerSwift26IGExploreListKitDataSource");
    if (IGTCanHook(explore, @selector(objectsForListAdapter:), @"Explore ads"))
        %init(ExploreAds, IGExploreListKitDataSource = explore);
    Class reelsData = objc_getClass("_TtC23IGSundialFeedDataSource23IGSundialFeedDataSource");
    if (IGTCanHook(reelsData, @selector(objectsForListAdapter:), @"reels suggested accounts"))
        %init(ReelsSuggestedUsers, IGSundialFeedDataSource = reelsData);
    if (IGTCanHook(objc_getClass("IGSundialFeedAdHandler"), @selector(_isAdsFree), @"reels ads"))
        %init(ReelsAds);
    Class ads = objc_getClass("IGAdRequestPaginationHandler");
    if (IGTCanHook(objc_getClass("IGStoryAdsResponseParser"), @selector(parsedObjectFromResponse:), @"ad sources")
        && IGTCanHook(objc_getClass("IGSundialAdsResponseParser"), @selector(parsedObjectFromResponse:), @"ad sources")
        && IGTCanHook(ads, @selector(_canFetchAdsForStoriesAdRequestWithAdRequestExtraInfo:paginationInfo:isHeadload:isPrefetch:), @"ad sources")
        && IGTCanHook(ads, @selector(_canFetchAdsForSundialAdRequestWithIsHeadload:allItems:seedItemId:containerModule:allowReusingOrganicItemsForFetchingAds:adRequestExtraInfo:adRequestType:hostMediaId:), @"ad sources"))
        %init(AdSources);
    Class contextual = objc_getClass("_TtC30IGContextualFeedViewController30IGContextualFeedViewController");
    Class chaining = objc_getClass("_TtC18IGPostChainingFeed28IGChainingFeedViewController");
    if (IGTCanHook(contextual, @selector(objectsForListAdapter:), @"feed ads") && IGTCanHook(chaining, @selector(objectsForListAdapter:), @"feed ads"))
        %init(OtherFeedAds, IGContextualFeedViewController = contextual, IGChainingFeedViewController = chaining);
    if (IGTCanHook(objc_getClass("IGFeedItemTextMediaAccessor"), @selector(isEligibleForMetaAIContextualEntrypoint), @"Meta AI"))
        %init(MetaAI);
    if (IGTCanHook(objc_getClass("IGFeedMediaPlaybackEligibility"),
                   @selector(isMediaEligibleForPlayback:mediaMap:withSubItem:), @"autoplay"))
        %init(Autoplay);
    if (IGTCanHook(objc_getClass("IGFeedItemMediaCell"), @selector(layoutSubviews), @"feed download"))
        %init(FeedDownload);
    Class header = objc_getClass("_TtC16IGHomeFeedHeader30IGHomeFeedHeaderViewController");
    if (IGTCanHook(header, @selector(viewDidAppear:), @"header button")
        && IGTCanHook(header, @selector(updateHeaderButtonsAlpha:animated:), @"header button"))
        %init(HeaderButton, IGHomeFeedHeaderViewController = header);
    if (IGTCanHook(objc_getClass("IGUFIButtonBarView"), @selector(layoutSubviews), @"post buttons")
        && IGTCanHook(objc_getClass("IGUFIInteractionCountsView"), @selector(layoutSubviews), @"post buttons"))
        %init(PostButtons);
    Class hint = objc_getClass("_TtC25IGModernFeedVideoOverlays34IGVideoPlayerFullScreenHintOverlay");
    if (IGTCanHook(hint, @selector(layoutOverlayViews), @"full screen button"))
        %init(FullScreenHint, IGVideoPlayerFullScreenHintOverlay = hint);
    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reel download")
        && IGTCanHook(reelUFI, @selector(configureWithViewModel:), @"reel download")
        && IGTCanHook(reelUFI, @selector(layoutSubviews), @"reel download"))
        %init(ReelDownload, IGSundialViewerVerticalUFI = reelUFI);
}
