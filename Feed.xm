// Feed clutter, ads, Meta AI, autoplay and downloads (feed posts and reels).
#import "IGT.h"
#import <objc/message.h>

@interface IGMainFeedListAdapterDataSource : NSObject @end
@interface IGSundialFeedAdHandler : NSObject @end
@interface IGFeedItemTextMediaAccessor : NSObject @end
@interface IGExploreListKitDataSource : NSObject @end
@interface IGFeedMediaPlaybackEligibility : NSObject @end
@interface IGFeedItemMediaCell : UICollectionViewCell @end
@interface IGSundialViewerVerticalUFI : UIView @end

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

// shortcut: suggested users and Threads units are matched by class name; confirm the names with
// "Log screen changes" on (it lists each feed object type once) and tighten these rules.
static BOOL IGTHideFeedObject(id o) {
    if (IGTFlag(@"hideSponsoredFeed") && IGTIsSponsored(o)) return YES;
    if (IGTFlag(@"hideSuggestedUsers") && IGTNameHas(o, @"SuggestedUser")) return YES;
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
    if (!IGTFlag(@"hideExploreAds") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTIsSponsored(o);
    }]];
}
%end
%end

%group ReelsAds
%hook IGSundialFeedAdHandler
- (BOOL)_isAdsFree {
    if (IGTFlag(@"hideReelsAds")) return YES; // Instagram's own ad-free path
    return %orig;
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

%group FeedDownload
%hook IGFeedItemMediaCell
- (void)layoutSubviews {
    %orig;
    UIButton *button = (UIButton *)[self.contentView viewWithTag:kDownloadButtonTag];
    if (!IGTFlag(@"downloadButton")) { button.hidden = YES; return; }
    if (!button) {
        __weak UIView *weakCell = self;
        button = IGTPillButton(@"Download", ^{
            if (weakCell) IGTDownloadMedia(IGTIvar(weakCell, "_post"));
        });
        button.tag = kDownloadButtonTag;
        [self.contentView addSubview:button];
    }
    button.hidden = NO;
    button.frame = CGRectMake(6, 6, 36, 36); // top-left: top-right holds the carousel counter
    [self.contentView bringSubviewToFront:button];
}
%end
%end

// 458 hands the UFI only a GraphQL fragment (no video URLs). Search the reel's cell for a view whose
// -media has a video/photo, or whose -video is an IGVideo (the view then stands in for the media).
static id IGTObjGetter(id o, SEL sel) {
    if (![o respondsToSelector:sel] || [o methodSignatureForSelector:sel].methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, sel);
}

static id IGTFindReelMedia(UIView *v, NSMutableArray *seen) {
    id m = IGTObjGetter(v, @selector(media)), vid = IGTObjGetter(v, @selector(video));
    if (m || vid) [seen addObject:[NSString stringWithFormat:@"%@(media=%@ video=%@)", [v class], [m class], [vid class]]];
    if ([m respondsToSelector:@selector(video)] || [m respondsToSelector:@selector(photo)]) return m;
    if ([vid respondsToSelector:@selector(videoVersions)] || [vid respondsToSelector:@selector(videoURLForCurrentNetworkConditions)]) return v;
    for (UIView *s in v.subviews) if ((m = IGTFindReelMedia(s, seen))) return m;
    return nil;
}

static void IGTCollectPlaybackViews(UIView *v, Class cls, NSMutableArray *out) {
    if ([v isKindOfClass:cls]) [out addObject:v];
    for (UIView *s in v.subviews) IGTCollectPlaybackViews(s, cls, out);
}

// 458's reel player view isn't inside the reel cell, so take the most visible playback view in the window.
// It keeps its IGVideo in a Swift ivar (`video: IGVideo?`, a plain object pointer) with no getter.
static id IGTVisibleReelVideo(UIWindow *window) {
    Class cls = objc_getClass("_TtC30IGSundialCommonUIVideoPlayback26IGSundialVideoPlaybackView");
    Ivar iv = cls ? class_getInstanceVariable(cls, "video") : NULL;
    if (!iv || !window) return nil;
    NSMutableArray *views = [NSMutableArray array];
    IGTCollectPlaybackViews(window, cls, views);
    UIView *best = nil;
    CGFloat bestArea = 0;
    for (UIView *v in views) {
        if (v.hidden || v.alpha < 0.05) continue;
        CGRect r = CGRectIntersection([v convertRect:v.bounds toView:nil], window.bounds);
        CGFloat area = CGRectIsNull(r) ? 0 : r.size.width * r.size.height;
        if (area > bestArea) { bestArea = area; best = v; }
    }
    id video = best ? object_getIvar(best, iv) : nil;
    IGTLog(@"reel playback views: %lu, visible pick %@, video %@", (unsigned long)views.count, best ? @"yes" : @"no", [video class]);
    return video;
}

static id IGTReelMedia(UIView *ufi) {
    UIView *root = ufi;
    while (root.superview && ![root isKindOfClass:UICollectionViewCell.class]) root = root.superview;
    NSMutableArray *seen = [NSMutableArray array];
    id m = IGTFindReelMedia(root, seen);
    if (m) return m;
    if ((m = IGTVisibleReelVideo(ufi.window))) return m;
    IGTLog(@"reel media not found under %@; candidates: %@", [root class], seen.count ? [seen componentsJoinedByString:@", "] : @"none");
    return objc_getAssociatedObject(ufi, &kReelMediaKey);
}

// The UFI often fades in after its last layout, so visibility is refreshed on alpha/hidden changes too.
static void IGTUpdateReelPill(UIView *ufi) {
    UIButton *pill = objc_getAssociatedObject(ufi, &kReelGestureKey);
    pill.hidden = !IGTFlag(@"downloadButton") || ufi.hidden || ufi.alpha < 0.05;
}

%group ReelDownload
%hook IGSundialViewerVerticalUFI
- (void)setAlpha:(CGFloat)alpha { %orig; IGTUpdateReelPill((UIView *)self); }
- (void)setHidden:(BOOL)hidden { %orig; IGTUpdateReelPill((UIView *)self); }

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
    pill.center = CGPointMake(CGRectGetMidX(ufi.frame), CGRectGetMinY(ufi.frame) - pill.bounds.size.height / 2 - 6);
    [container bringSubviewToFront:pill];
}
%end
%end

%ctor {
    if (IGTCanHook(objc_getClass("IGMainFeedListAdapterDataSource"), @selector(objectsForListAdapter:), @"feed filter"))
        %init(FeedFilter);
    Class explore = objc_getClass("_TtC28IGExploreViewControllerSwift26IGExploreListKitDataSource");
    if (IGTCanHook(explore, @selector(objectsForListAdapter:), @"Explore ads"))
        %init(ExploreAds, IGExploreListKitDataSource = explore);
    if (IGTCanHook(objc_getClass("IGSundialFeedAdHandler"), @selector(_isAdsFree), @"reels ads"))
        %init(ReelsAds);
    if (IGTCanHook(objc_getClass("IGFeedItemTextMediaAccessor"), @selector(isEligibleForMetaAIContextualEntrypoint), @"Meta AI"))
        %init(MetaAI);
    if (IGTCanHook(objc_getClass("IGFeedMediaPlaybackEligibility"),
                   @selector(isMediaEligibleForPlayback:mediaMap:withSubItem:), @"autoplay"))
        %init(Autoplay);
    if (IGTCanHook(objc_getClass("IGFeedItemMediaCell"), @selector(layoutSubviews), @"feed download"))
        %init(FeedDownload);
    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reel download")
        && IGTCanHook(reelUFI, @selector(configureWithViewModel:), @"reel download")
        && IGTCanHook(reelUFI, @selector(layoutSubviews), @"reel download"))
        %init(ReelDownload, IGSundialViewerVerticalUFI = reelUFI);
}
