// Feed clutter, ads, Meta AI, autoplay and downloads (feed posts and reels).
#import "IGT.h"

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

// shortcut: suggested users and Threads units are matched by class name; confirm the names with
// "Log screen changes" on (it lists each feed object type once) and tighten these rules.
static BOOL IGTHideFeedObject(id o, Class media) {
    if (IGTFlag(@"hideSponsoredFeed") && [o isKindOfClass:media]
        && [o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]) return YES;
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
    Class media = objc_getClass("IGMedia");
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !IGTHideFeedObject(o, media);
    }]];
}
%end
%end

// An Explore object is a media or a grid item wrapping one (-model).
static BOOL IGTIsSponsored(id o) {
    if ([o respondsToSelector:@selector(isSponsored)] && [o isSponsored]) return YES;
    if ([o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]) return YES;
    id model = [o respondsToSelector:@selector(model)] ? [o performSelector:@selector(model)] : nil;
    return model && model != o && IGTIsSponsored(model);
}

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
        button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            if (weakCell) IGTDownloadMedia(IGTIvar(weakCell, "_post"));
        }]];
        [button setImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"] forState:UIControlStateNormal];
        button.tintColor = UIColor.whiteColor;
        button.tag = kDownloadButtonTag;
        button.accessibilityLabel = @"Download";
        button.layer.shadowOpacity = 0.5;
        button.layer.shadowRadius = 3;
        button.layer.shadowOffset = CGSizeZero;
        [self.contentView addSubview:button];
    }
    button.hidden = NO;
    button.frame = CGRectMake(4, 4, 44, 44); // top-left: top-right holds the carousel counter
    [self.contentView bringSubviewToFront:button];
}
%end
%end

%group ReelDownload
%hook IGSundialViewerVerticalUFI
- (void)configureWithMedia:(id)media interactionCountVisibilityHelper:(id)helper {
    %orig;
    objc_setAssociatedObject(self, &kReelMediaKey, media, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (objc_getAssociatedObject(self, &kReelGestureKey)) return;
    id comment = [self respondsToSelector:@selector(commentButton)] ? [(id<IGTMediaLike>)self commentButton] : nil;
    if (![comment isKindOfClass:UIView.class]) return;

    __weak UIView *weakUFI = self;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) {
        if (g.state != UIGestureRecognizerStateBegan || !IGTFlag(@"downloadButton") || !weakUFI) return;
        IGTDownloadMedia(objc_getAssociatedObject(weakUFI, &kReelMediaKey));
    };
    [(UIView *)comment addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)]];
    objc_setAssociatedObject(self, &kReelGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reel download"))
        %init(ReelDownload, IGSundialViewerVerticalUFI = reelUFI);
}
