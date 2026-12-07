// Feed clutter, autoplay and downloads (feed posts and reels).
#import "IGT.h"

@interface IGMainFeedListAdapterDataSource : NSObject @end
@interface IGFeedMediaPlaybackEligibility : NSObject @end
@interface IGFeedItemMediaCell : UICollectionViewCell @end
@interface IGSundialViewerVerticalUFI : UIView @end

static const NSInteger kDownloadButtonTag = 0x16C0;
static char kReelMediaKey, kReelGestureKey;

%group Sponsored
%hook IGMainFeedListAdapterDataSource
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTFlag(@"hideSponsoredFeed") || ![objects isKindOfClass:NSArray.class]) return objects;
    Class media = objc_getClass("IGMedia");
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        return !([o isKindOfClass:media] && [o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]);
    }]];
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
    if (IGTCanHook(objc_getClass("IGMainFeedListAdapterDataSource"), @selector(objectsForListAdapter:), @"sponsored filter"))
        %init(Sponsored);
    if (IGTCanHook(objc_getClass("IGFeedMediaPlaybackEligibility"),
                   @selector(isMediaEligibleForPlayback:mediaMap:withSubItem:), @"autoplay"))
        %init(Autoplay);
    if (IGTCanHook(objc_getClass("IGFeedItemMediaCell"), @selector(layoutSubviews), @"feed download"))
        %init(FeedDownload);
    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(configureWithMedia:interactionCountVisibilityHelper:), @"reel download"))
        %init(ReelDownload, IGSundialViewerVerticalUFI = reelUFI);
}
