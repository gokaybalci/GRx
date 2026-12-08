// Stories: viewer buttons (action, mark seen, mentions), sticker reveals (quiz answer, poll votes, "message to
// reveal" photos), skipping sponsored stories, viewers search, and creation tweaks (30s music, color library).
#import "IGT.h"
#import <AVFoundation/AVFoundation.h>

@interface IGStoryViewerViewController : UIViewController @end
@interface IGStoryFullscreenOverlayView : UIView @end
@interface IGStoryViewersListViewController : UIViewController @end
@interface IGStoryTextEntryViewController : UIViewController @end
@interface IGMusicStickerEditor : UIViewController @end
@interface IGAudioEditorClipDurationPicker : NSObject @end
@interface IGAudioEditorClipDurationPickerContentView : UIView @end
@interface IGStoryCommentExperimentHelpers : NSObject @end

// Instagram selectors we call; every call is respondsToSelector-guarded.
@protocol IGTStoryCalls <NSObject>
@optional
- (id)collectionView;
- (id)adapter;
- (void)performUpdatesAnimated:(BOOL)animated completion:(id)completion;
- (BOOL)moreInstagramViewersAvailable;
- (void)willDisplayPaginationSpinner;
- (void)_setColor:(UIColor *)color;
- (void)textViewControllerDidUpdateWithGradientColors:(NSArray *)colors;
- (void)setStickerColor:(UIColor *)color;
@end

static const NSInteger kStoryButtonsTag = 0x16C1;
static const NSInteger kEyeButtonTag = 0x16C2;
static const NSInteger kActionButtonTag = 0x16C3;
static const NSInteger kMentionsButtonTag = 0x16C4;
static const NSInteger kOverlayTag = 0x16C5;
static const NSInteger kLookTag = 0x16C6;
static const NSInteger kBadgeTag = 0x16C7;
static const NSInteger kColorButtonTag = 0x16C8;

// The story item is either an IGMedia itself or a wrapper exposing -media.
static id IGTStoryMedia(id item) {
    Class media = objc_getClass("IGMedia");
    if ([item isKindOfClass:media]) return item;
    return [item respondsToSelector:@selector(media)] ? [item media] : nil;
}

static NSArray *IGTArray(id obj, NSString *key) {
    id v = IGTSafeValue(obj, key);
    return [v isKindOfClass:NSArray.class] ? v : @[];
}

static NSString *IGTText(id obj, NSString *key) {
    id v = IGTSafeValue(obj, key);
    return [v isKindOfClass:NSString.class] ? v : nil;
}

static NSURL *IGTURL(id v) {
    if ([v isKindOfClass:NSURL.class]) return v;
    return [v isKindOfClass:NSString.class] ? [NSURL URLWithString:v] : nil;
}

// 458 story ads may be wrapper types (like feed's IGAdItem) without isSponsored; also check sponsoredPostInfo and the class name.
static BOOL IGTStoryIsAd(id o) {
    if (!o) return NO;
    if ([o respondsToSelector:@selector(isSponsored)] && [o isSponsored]) return YES;
    if ([o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]) return YES;
    NSString *name = NSStringFromClass([o class]);
    return [name rangeOfString:@"AdItem"].location != NSNotFound || [name rangeOfString:@"Sponsored"].location != NSNotFound;
}

#pragma mark - Buttons

static UIButton *IGTStoryButton(NSString *symbol, NSString *label, void (^tap)(void)) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) { tap(); }]];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22]]
       forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.accessibilityLabel = label;
    b.layer.shadowOpacity = 0.5;
    b.layer.shadowRadius = 3;
    b.layer.shadowOffset = CGSizeZero;
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:44].active = YES;
    return b;
}

// Button Look: Default (shadow only), Blur, or Solid circle behind the icon.
static void IGTApplyButtonLook(UIButton *b) {
    NSString *look = IGTString(@"storyButtonLook");
    [[b viewWithTag:kLookTag] removeFromSuperview];
    b.backgroundColor = nil;
    b.layer.cornerRadius = 22;
    if ([look isEqualToString:@"solid"]) b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    else if ([look isEqualToString:@"blur"]) {
        UIVisualEffectView *fx = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        fx.tag = kLookTag;
        fx.frame = CGRectMake(0, 0, 44, 44);
        fx.userInteractionEnabled = NO;
        fx.layer.cornerRadius = 22;
        fx.clipsToBounds = YES;
        [b insertSubview:fx atIndex:0];
    }
}

static void IGTPresent(UIViewController *vc) {
    [IGTTopViewController() presentViewController:vc animated:YES completion:nil];
}

// Full screen: photos in GRx's image viewer, videos in the system player.
static void IGTExpandMedia(id<IGTMediaLike> media) {
    id video = [media respondsToSelector:@selector(video)] ? media.video : nil;
    if (video) {
        NSURL *url = nil;
        id versions = [video respondsToSelector:@selector(videoVersions)] ? [video videoVersions] : nil;
        if ([versions isKindOfClass:NSArray.class] && [versions count])
            url = IGTURL(IGTSafeValue([versions firstObject], @"urlString") ?: IGTSafeValue([versions firstObject], @"url"));
        if (!url && [video respondsToSelector:@selector(videoURLForCurrentNetworkConditions)])
            url = IGTURL([video videoURLForCurrentNetworkConditions]);
        UIViewController *player = [NSClassFromString(@"AVPlayerViewController") new];
        if (!url || !player) { IGTToast(@"Can't open this video"); return; }
        AVPlayer *avPlayer = [AVPlayer playerWithURL:url];
        [player setValue:avPlayer forKey:@"player"];
        IGTPresent(player);
        [avPlayer play];
        return;
    }
    id photo = [media respondsToSelector:@selector(photo)] ? media.photo : nil;
    NSURL *url = [photo respondsToSelector:@selector(imageURLForWidth:)] ? IGTURL([photo imageURLForWidth:10000]) : nil;
    if (!url) { IGTToast(@"Nothing to expand"); return; }
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ image ? IGTShowImage(image) : IGTToast(@"Couldn't load the photo"); });
    }] resume];
}

// source: the story's section controller or the viewer; both answer currentStoryItem.
static id IGTCurrentStoryMedia(id vc) {
    id item = [vc respondsToSelector:@selector(currentStoryItem)] ? [(id<IGTMediaLike>)vc currentStoryItem] : nil;
    return IGTStoryMedia(item);
}

// Customize Menu: the action button opens a menu, or runs one action straight away.
static void IGTConfigureActionButton(UIButton *b, id vc) {
    __weak id weakVC = vc;
    UIAction *download = [UIAction actionWithTitle:@"Download" image:[UIImage systemImageNamed:@"arrow.down.circle"] identifier:nil
                                           handler:^(UIAction *a) { IGTDownloadMedia(IGTCurrentStoryMedia(weakVC)); }];
    UIAction *expand = [UIAction actionWithTitle:@"Expand" image:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"] identifier:nil
                                         handler:^(UIAction *a) { IGTExpandMedia(IGTCurrentStoryMedia(weakVC)); }];
    b.menu = [UIMenu menuWithTitle:@"" children:@[download, expand]];
    NSString *tap = IGTString(@"storyActionTap");
    b.showsMenuAsPrimaryAction = !([tap isEqualToString:@"download"] || [tap isEqualToString:@"expand"]);
}

static void IGTActionButtonTapped(id vc) {
    // Only reached when the menu isn't the primary action.
    if ([IGTString(@"storyActionTap") isEqualToString:@"expand"]) IGTExpandMedia(IGTCurrentStoryMedia(vc));
    else IGTDownloadMedia(IGTCurrentStoryMedia(vc));
}

// Usernames mentioned on a story, without duplicates, as @[username, full name].
static NSArray<NSArray<NSString *> *> *IGTStoryMentions(id media) {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id mention in IGTArray(media, @"reelMentions")) {
        id user = IGTSafeValue(mention, @"user");
        NSString *name = IGTText(user, @"username");
        if (!name.length || [seen containsObject:name]) continue;
        [seen addObject:name];
        [out addObject:@[name, IGTText(user, @"fullName") ?: @""]];
    }
    return out;
}

static void IGTShowMentions(NSArray<NSArray<NSString *> *> *mentions) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Mentions" message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSArray<NSString *> *m in mentions) {
        NSString *title = m[1].length ? [NSString stringWithFormat:@"@%@ · %@", m[0], m[1]] : [@"@" stringByAppendingString:m[0]];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSURLComponents *c = [NSURLComponents componentsWithString:@"instagram://user"];
            c.queryItems = @[[NSURLQueryItem queryItemWithName:@"username" value:m[0]]];
            [UIApplication.sharedApplication openURL:c.URL options:@{} completionHandler:nil];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    IGTPresent(sheet);
}

static void IGTUpdateMentionsButton(UIButton *b, id media) {
    NSArray *mentions = IGTFlag(@"storyMentionsButton") ? IGTStoryMentions(media) : @[];
    b.hidden = mentions.count == 0;
    ((UILabel *)[b viewWithTag:kBadgeTag]).text = [NSString stringWithFormat:@"%lu", (unsigned long)mentions.count];
}

#pragma mark - Sticker overlays

// Where the story media sits: full width, 9:16, from the top of the safe area.
// shortcut: assumes Instagram's default story layout; if pills drift on some phones, read the media view's frame instead.
static CGRect IGTStoryMediaRect(UIView *root) {
    CGFloat w = root.bounds.size.width;
    return CGRectMake(0, root.safeAreaInsets.top, w, w * 16 / 9);
}

static UILabel *IGTPill(NSString *text) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.numberOfLines = 2;
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    l.textColor = UIColor.whiteColor;
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    l.layer.cornerRadius = 10;
    l.clipsToBounds = YES;
    return l;
}

// A pill just above a sticker; x/y/width/height on the tappable object are fractions of the media.
static void IGTAddPillAboveSticker(UIView *overlay, id sticker, NSString *text) {
    CGRect r = overlay.bounds;
    CGFloat x = [IGTSafeValue(sticker, @"x") doubleValue], y = [IGTSafeValue(sticker, @"y") doubleValue];
    CGFloat h = [IGTSafeValue(sticker, @"height") doubleValue];
    UILabel *pill = IGTPill(text);
    CGSize size = [pill sizeThatFits:CGSizeMake(r.size.width - 32, 60)];
    size = CGSizeMake(MIN(size.width + 20, r.size.width - 16), size.height + 10);
    CGFloat top = (y - h / 2) * r.size.height - size.height - 6;
    CGFloat left = x * r.size.width - size.width / 2;
    pill.frame = CGRectMake(MAX(8, MIN(left, r.size.width - size.width - 8)), MAX(8, top), size.width, size.height);
    [overlay addSubview:pill];
}

static NSString *IGTPollSummary(id poll) {
    NSMutableArray *parts = [NSMutableArray array];
    for (id tally in IGTArray(poll, @"tallies")) {
        NSString *text = IGTText(tally, @"text") ?: @"?";
        [parts addObject:[NSString stringWithFormat:@"%@: %ld", text, (long)[IGTSafeValue(tally, @"totalCount") integerValue]]];
    }
    return parts.count ? [parts componentsJoinedByString:@"  ·  "] : nil;
}

static BOOL IGTHasAnswered(id value) {
    return [value isKindOfClass:NSNumber.class] && [value integerValue] >= 0;
}

static NSUInteger gOverlayGeneration;

static void IGTUpdateStoryOverlay(UIView *root, id media) {
    [[root viewWithTag:kOverlayTag] removeFromSuperview];
    gOverlayGeneration++;
    if (!media) return;
    UIView *overlay = [[UIView alloc] initWithFrame:IGTStoryMediaRect(root)];
    overlay.tag = kOverlayTag;
    overlay.userInteractionEnabled = NO;

    if (IGTFlag(@"unblurRevealStories")) {
        id reveal = IGTArray(media, @"storyRevealStickers").firstObject;
        NSURL *url = IGTURL(IGTSafeValue(reveal, @"originalImageURLString"));
        if (url) {
            IGTLog(@"reveal sticker: original %@", url);
            UIImageView *image = [[UIImageView alloc] initWithFrame:overlay.bounds];
            image.contentMode = UIViewContentModeScaleAspectFill;
            image.clipsToBounds = YES;
            [overlay addSubview:image];
            NSUInteger generation = gOverlayGeneration;
            [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
                UIImage *img = data ? [UIImage imageWithData:data] : nil;
                dispatch_async(dispatch_get_main_queue(), ^{ if (generation == gOverlayGeneration) image.image = img; });
            }] resume];
        }
    }
    if (IGTFlag(@"showPollVotes")) {
        for (id tappable in IGTArray(media, @"storyPolls")) {
            id poll = IGTSafeValue(tappable, @"pollSticker");
            NSString *summary = IGTHasAnswered(IGTSafeValue(poll, @"viewerVote")) ? nil : IGTPollSummary(poll);
            if (summary) IGTAddPillAboveSticker(overlay, tappable, summary);
        }
    }
    if (IGTFlag(@"showQuizAnswer")) {
        for (id tappable in IGTArray(media, @"storyQuizs")) {
            id quiz = IGTSafeValue(tappable, @"quizSticker");
            id correct = IGTSafeValue(quiz, @"correctAnswer");
            NSArray *tallies = IGTArray(quiz, @"tallies");
            if (![correct isKindOfClass:NSNumber.class] || IGTHasAnswered(IGTSafeValue(quiz, @"viewerAnswer"))) continue;
            NSInteger i = [correct integerValue];
            if (i < 0 || i >= (NSInteger)tallies.count) continue;
            IGTAddPillAboveSticker(overlay, tappable, [@"✓ " stringByAppendingString:IGTText(tallies[i], @"text") ?: @"?"]);
        }
    }
    if (overlay.subviews.count) [root addSubview:overlay];
}

// root: the story overlay; the buttons go on it, as Sparkle's do, so they show whichever controller holds it.
static void IGTUpdateStory(id vc, UIView *root, id media) {
    UIStackView *stack = (UIStackView *)[root viewWithTag:kStoryButtonsTag];
    if (!stack) {
        __weak id weakVC = vc;
        UIButton *action = IGTPillButton(@"Story actions", ^{ IGTActionButtonTapped(weakVC); });
        action.tag = kActionButtonTag;
        [action.widthAnchor constraintEqualToConstant:44].active = YES;
        [action.heightAnchor constraintEqualToConstant:44].active = YES;
        UIButton *eye = IGTStoryButton(@"eye.fill", @"Mark story seen", ^{ IGTMarkCurrentStorySeen(NO); });
        eye.tag = kEyeButtonTag;
        UIButton *mentions = IGTStoryButton(@"at", @"Mentions", ^{ IGTShowMentions(IGTStoryMentions(IGTCurrentStoryMedia(weakVC))); });
        mentions.tag = kMentionsButtonTag;
        UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(28, 0, 18, 16)];
        badge.tag = kBadgeTag;
        badge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        badge.textColor = UIColor.blackColor;
        badge.backgroundColor = UIColor.whiteColor;
        badge.textAlignment = NSTextAlignmentCenter;
        badge.layer.cornerRadius = 8;
        badge.clipsToBounds = YES;
        [mentions addSubview:badge];
        stack = [[UIStackView alloc] initWithArrangedSubviews:@[action, eye, mentions]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 8;
        stack.tag = kStoryButtonsTag;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:stack];
        // Right edge, below the progress bar and the close/more buttons.
        [stack.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-8].active = YES;
        [stack.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:72].active = YES;
    }
    UIButton *action = (UIButton *)[stack viewWithTag:kActionButtonTag];
    UIButton *eye = (UIButton *)[stack viewWithTag:kEyeButtonTag];
    UIButton *mentions = (UIButton *)[stack viewWithTag:kMentionsButtonTag];
    action.hidden = !IGTFlag(@"storyButtons");
    eye.hidden = !IGTFlag(@"noStorySeen");
    IGTConfigureActionButton(action, vc);
    IGTUpdateMentionsButton(mentions, media);
    for (UIButton *b in @[action, eye, mentions]) IGTApplyButtonLook(b);

    IGTUpdateStoryOverlay(root, media);
    [root bringSubviewToFront:stack];
}

%group StoryViewer
%hook IGStoryViewerViewController
- (void)updateFocusedModelItem:(id)item {
    %orig;
    id media = IGTStoryMedia(item);
    if (!IGTHideAds(@"hideStoryAds")) return;
    // 458 focuses a whole reel (IGStoryViewerViewModel), not a story: check the story on screen, and the reel's
    // items. Only a reel made of ads counts, so a friend's reel with one ad slotted in isn't skipped whole.
    id current = [self respondsToSelector:@selector(currentStoryItem)] ? [(id<IGTMediaLike>)self currentStoryItem] : nil;
    NSArray *items = IGTArray(item, @"items");
    BOOL allAds = items.count > 0;
    for (id it in items) if (!IGTStoryIsAd(it) && !IGTStoryIsAd(IGTStoryMedia(it))) { allAds = NO; break; }
    BOOL sponsored = IGTStoryIsAd(item) || IGTStoryIsAd(media) || IGTStoryIsAd(current) || IGTStoryIsAd(IGTStoryMedia(current)) || allAds;
    static NSMutableSet *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *type = [NSString stringWithFormat:@"%@/%@/%@", [item class], [current class], [items.firstObject class]];
    if (![logged containsObject:type]) { [logged addObject:type]; IGTLog(@"story item type: %@%@", type, sponsored ? @" (ad)" : @""); }
    if (!sponsored || ![self respondsToSelector:@selector(advancePastLastItemWithNavigationAction:)]) return;
    IGTLog(@"skipping sponsored story");
    __weak id weakSelf = self;
    // shortcut: navigation action 0 is a guess at "automatic"; check the log if ads still show.
    dispatch_async(dispatch_get_main_queue(), ^{ [(id<IGTMediaLike>)weakSelf advancePastLastItemWithNavigationAction:0]; });
}
%end
%end

#pragma mark - Story overlay

// 458 doesn't always call viewDidAppear/updateFocusedModelItem when stories open from the tray, so (like Sparkle)
// GRx's story buttons and archive run from the story overlay's layout, which runs for every story shown.
static __weak id gActiveStory;
static char kShownMediaKey;

id IGTActiveStoryViewer(void) { return gActiveStory; }

// Sparkle's lookup (SPKStoryContextFromOverlay): the overlay sits in a list cell, and the list adapter gives the
// cell's IGStoryFullscreenSectionController, which holds the story on screen. This works however the viewer was
// opened; from the tray the overlay isn't inside an IGStoryViewerViewController, so that is only the fallback.
static id IGTStoryForOverlay(UIView *overlay) {
    SEL sectionForView = NSSelectorFromString(@"sectionControllerForView:");
    for (UIView *v = overlay.superview; v; v = v.superview) {
        if (![v isKindOfClass:UICollectionViewCell.class]) continue;
        UIView *list = v.superview;
        while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
        id adapter = ((UICollectionView *)list).dataSource;
        if (![adapter respondsToSelector:sectionForView]) continue;
        id section = ((id (*)(id, SEL, id))objc_msgSend)(adapter, sectionForView, v);
        if ([section respondsToSelector:@selector(currentStoryItem)]) return section;
    }
    Class viewer = objc_getClass("IGStoryViewerViewController");
    for (UIResponder *r = overlay; r; r = r.nextResponder) if ([r isKindOfClass:viewer]) return r;
    static BOOL logged;
    if (!logged) {
        logged = YES;
        UIResponder *r = overlay;
        while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
        IGTLog(@"story overlay: no story (in %@, superview %@)", r.class, overlay.superview.class);
    }
    return nil;
}

%group StoryOverlay
%hook IGStoryFullscreenOverlayView
- (void)layoutSubviews {
    %orig;
    id vc = IGTStoryForOverlay(self);
    if (!vc) return;
    gActiveStory = vc;
    id media = IGTCurrentStoryMedia(vc);
    UIView *stack = [self viewWithTag:kStoryButtonsTag];
    if (stack && media == objc_getAssociatedObject(self, &kShownMediaKey)) { [self bringSubviewToFront:stack]; return; }
    objc_setAssociatedObject(self, &kShownMediaKey, media, OBJC_ASSOCIATION_ASSIGN); // only compared, never used
    IGTUpdateStory(vc, self, media);
    IGTArchiveReel(vc);
}
%end
%end

#pragma mark - Hide story comments

%group StoryComments
%hook IGStoryCommentExperimentHelpers
+ (BOOL)storyCommentConsumptionIsEnabledWithLauncherSet:(id)launcherSet {
    return IGTFlag(@"hideStoryComments") ? NO : %orig;
}
%end
%end

#pragma mark - Search viewers

static char kViewerQueryKey, kViewerSearchBarKey, kViewerShiftedFrameKey, kViewerLoadRoundsKey;

@interface IGTViewerSearch : NSObject <UISearchBarDelegate>
@property (nonatomic, weak) UIViewController *list;
@end

// Loads the next page the way Instagram does: show the bottom of the list, where the pagination spinner lives.
static void IGTLoadMoreViewers(UIViewController *vc) {
    id controller = IGTIvar(vc, "_listController");
    NSInteger rounds = [objc_getAssociatedObject(vc, &kViewerLoadRoundsKey) integerValue];
    BOOL more = [controller respondsToSelector:@selector(moreInstagramViewersAvailable)] && [controller moreInstagramViewersAvailable];
    if (!more || rounds >= 200) return; // 200 pages is far past any real viewer count
    objc_setAssociatedObject(vc, &kViewerLoadRoundsKey, @(rounds + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIScrollView *cv = [vc respondsToSelector:@selector(collectionView)] ? [(id<IGTStoryCalls>)vc collectionView] : nil;
    if ([cv isKindOfClass:UIScrollView.class]) {
        [cv setContentOffset:CGPointMake(0, MAX(0, cv.contentSize.height - cv.bounds.size.height + cv.adjustedContentInset.bottom)) animated:NO];
        [cv layoutIfNeeded];
    }
    if ([vc respondsToSelector:@selector(willDisplayPaginationSpinner)]) [(id<IGTStoryCalls>)vc willDisplayPaginationSpinner];
}

static void IGTReloadViewerList(UIViewController *vc) {
    id adapter = [vc respondsToSelector:@selector(adapter)] ? [(id<IGTStoryCalls>)vc adapter] : nil;
    if ([adapter respondsToSelector:@selector(performUpdatesAnimated:completion:)]) [adapter performUpdatesAnimated:YES completion:nil];
}

@implementation IGTViewerSearch
- (void)searchBarTextDidBeginEditing:(UISearchBar *)bar {
    UIViewController *vc = self.list;
    if (vc && !objc_getAssociatedObject(vc, &kViewerLoadRoundsKey)) IGTLoadMoreViewers(vc); // first search loads everyone
}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    UIViewController *vc = self.list;
    objc_setAssociatedObject(vc, &kViewerQueryKey, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    IGTReloadViewerList(vc);
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }
@end

static BOOL IGTViewerMatches(id object, NSString *query) {
    if (![object isKindOfClass:objc_getClass("_TtC19IGStoryViewerSource19IGStoryViewerSource")]) return YES; // headers, stickers, footers
    id user = IGTSafeValue(object, @"user");
    for (NSString *key in @[@"username", @"fullName"]) {
        NSString *s = IGTText(user, key);
        if (s && [s rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

%group ViewerSearch
%hook IGStoryViewersListViewController
- (void)viewDidLoad {
    %orig;
    if (!IGTFlag(@"searchStoryViewers")) return;
    IGTViewerSearch *search = [IGTViewerSearch new];
    search.list = self;
    UISearchBar *bar = [UISearchBar new];
    bar.searchBarStyle = UISearchBarStyleMinimal;
    bar.placeholder = @"Search viewers";
    bar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    bar.delegate = search;
    objc_setAssociatedObject(bar, &kViewerSearchBarKey, search, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the bar keeps its delegate alive
    objc_setAssociatedObject(self, &kViewerSearchBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.view addSubview:bar];
}

- (void)viewDidLayoutSubviews {
    %orig;
    UISearchBar *bar = objc_getAssociatedObject(self, &kViewerSearchBarKey);
    UIView *cv = [self respondsToSelector:@selector(collectionView)] ? [(id<IGTStoryCalls>)self collectionView] : nil;
    if (!bar || ![cv isKindOfClass:UIView.class] || cv.superview != self.view) return;
    UIView *native = IGTIvar(self, "_searchBar");
    if ([native isKindOfClass:UIView.class] && native.window && !native.hidden) { bar.hidden = YES; return; } // Instagram's own search is showing
    // Move the list down once per layout pass Instagram makes; our own last frame means it's already moved.
    NSValue *shifted = objc_getAssociatedObject(self, &kViewerShiftedFrameKey);
    if (shifted && CGRectEqualToRect(shifted.CGRectValue, cv.frame)) return;
    CGRect f = cv.frame;
    const CGFloat h = 52;
    bar.frame = CGRectMake(f.origin.x, f.origin.y, f.size.width, h);
    cv.frame = CGRectMake(f.origin.x, f.origin.y + h, f.size.width, MAX(0, f.size.height - h));
    objc_setAssociatedObject(self, &kViewerShiftedFrameKey, [NSValue valueWithCGRect:cv.frame], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.view bringSubviewToFront:bar];
}

- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    NSString *query = [objc_getAssociatedObject(self, &kViewerQueryKey) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!query.length || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) { return IGTViewerMatches(o, query); }]];
}

- (void)storyViewersListControllerDidFinishFetchFromSource:(NSInteger)source fetchedViewersCount:(NSInteger)count success:(BOOL)success error:(id)error {
    %orig;
    if (!success || !objc_getAssociatedObject(self, &kViewerLoadRoundsKey)) return; // only while loading everyone for a search
    __weak UIViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weakSelf) IGTLoadMoreViewers(weakSelf);
    });
}
%end
%end

#pragma mark - 30-second music

%group Music30
%hook IGAudioEditorClipDurationPicker
- (void)setMaxDuration:(double)duration {
    %orig(IGTFlag(@"storyMusic30") && duration < 30 ? 30 : duration);
}
%end
%hook IGAudioEditorClipDurationPickerContentView
- (void)setMaxLength:(NSInteger)length {
    %orig(IGTFlag(@"storyMusic30") && length < 30 ? 30 : length);
}
%end
%end

#pragma mark - Color library (Gradient Text)

// Saved colors, newest first: "RRGGBB" for a solid, "RRGGBB,RRGGBB" for a gradient; ";" between entries.
static NSMutableArray<NSString *> *IGTColorLibrary(void) {
    NSString *saved = IGTString(@"storyColorLibrary");
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *e in [saved componentsSeparatedByString:@";"]) if (e.length) [out addObject:e];
    return out;
}

static void IGTSaveToColorLibrary(NSString *entry) {
    NSMutableArray *library = IGTColorLibrary();
    [library removeObject:entry];
    [library insertObject:entry atIndex:0];
    IGTSet(@"storyColorLibrary", [library componentsJoinedByString:@";"]);
}

static NSArray<UIColor *> *IGTColorsOfEntry(NSString *entry) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *hex in [entry componentsSeparatedByString:@","]) { UIColor *c = IGTColorFromHex(hex); if (c) [out addObject:c]; }
    return out;
}

static UIImage *IGTSwatch(NSArray<UIColor *> *colors) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
    return [[r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 22, 22)] addClip];
        if (colors.count < 2) { [colors.firstObject setFill]; UIRectFill(CGRectMake(0, 0, 24, 24)); return; }
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)colors[0].CGColor, (id)colors[1].CGColor], NULL);
        CGContextDrawLinearGradient(ctx.CGContext, g, CGPointMake(0, 0), CGPointMake(24, 24), 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(space);
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// Picks one color with the system picker, then calls back; holds itself until the picker closes.
@interface IGTColorPick : NSObject <UIColorPickerViewControllerDelegate>
@property (nonatomic, copy) void (^done)(UIColor *color);
@property (nonatomic, strong) IGTColorPick *keepAlive;
@end
@implementation IGTColorPick
+ (void)pickWithTitle:(NSString *)title done:(void (^)(UIColor *))done {
    IGTColorPick *pick = [IGTColorPick new];
    pick.done = done;
    pick.keepAlive = pick;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.title = title;
    picker.supportsAlpha = NO;
    picker.delegate = pick;
    IGTPresent(picker);
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    if (self.done) self.done(picker.selectedColor);
    self.done = nil;
    self.keepAlive = nil;
}
@end

// apply gets one color (solid) or two (gradient); gradients only where the editor supports them.
static void IGTShowColorLibrary(BOOL gradients, void (^apply)(NSArray<UIColor *> *colors)) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Colors" message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *entry in IGTColorLibrary()) {
        NSArray *colors = IGTColorsOfEntry(entry);
        if (!colors.count || (colors.count > 1 && !gradients)) continue;
        NSString *title = [@"#" stringByAppendingString:[[entry uppercaseString] stringByReplacingOccurrencesOfString:@"," withString:@" → #"]];
        UIAlertAction *a = [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { apply(colors); }];
        [a setValue:IGTSwatch(colors) forKey:@"image"];
        [sheet addAction:a];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"New Color…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [IGTColorPick pickWithTitle:@"Color" done:^(UIColor *c) {
            IGTSaveToColorLibrary(IGTHexFromColor(c));
            apply(@[c]);
        }];
    }]];
    if (gradients) [sheet addAction:[UIAlertAction actionWithTitle:@"New Gradient…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [IGTColorPick pickWithTitle:@"Start Color" done:^(UIColor *start) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [IGTColorPick pickWithTitle:@"End Color" done:^(UIColor *end) {
                    IGTSaveToColorLibrary([NSString stringWithFormat:@"%@,%@", IGTHexFromColor(start), IGTHexFromColor(end)]);
                    apply(@[start, end]);
                }];
            });
        }];
    }]];
    if (IGTColorLibrary().count) [sheet addAction:[UIAlertAction actionWithTitle:@"Clear Library" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        IGTConfirm(@"Delete every saved color?", @"Delete", ^{ IGTSet(@"storyColorLibrary", @""); });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    IGTPresent(sheet);
}

static void IGTAddColorButton(UIViewController *vc, BOOL gradients, void (^apply)(NSArray<UIColor *> *colors)) {
    if (!IGTFlag(@"storyGradientText") || [vc.view viewWithTag:kColorButtonTag]) return;
    UIButton *b = IGTStoryButton(@"paintpalette.fill", @"Color library", ^{ IGTShowColorLibrary(gradients, apply); });
    b.tag = kColorButtonTag;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [vc.view addSubview:b];
    // Left edge, below the editor's top bar.
    [b.leadingAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.leadingAnchor constant:12].active = YES;
    [b.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:64].active = YES;
}

%group TextColors
%hook IGStoryTextEntryViewController
- (void)viewDidLoad {
    %orig;
    __weak UIViewController *weakSelf = self;
    IGTAddColorButton(self, [self respondsToSelector:@selector(textViewControllerDidUpdateWithGradientColors:)], ^(NSArray<UIColor *> *colors) {
        id<IGTStoryCalls> vc = (id<IGTStoryCalls>)weakSelf;
        // Instagram's own gradient text takes the color list; a solid goes through its color picker path.
        if (colors.count > 1) [vc textViewControllerDidUpdateWithGradientColors:colors];
        else if ([vc respondsToSelector:@selector(_setColor:)]) [vc _setColor:colors.firstObject];
    });
}
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *b = [self.view viewWithTag:kColorButtonTag];
    if (b) [self.view bringSubviewToFront:b];
}
%end
%end

%group MusicColors
%hook IGMusicStickerEditor
- (void)viewDidLoad {
    %orig;
    __weak UIViewController *weakSelf = self;
    IGTAddColorButton(self, NO, ^(NSArray<UIColor *> *colors) {
        id<IGTStoryCalls> vc = (id<IGTStoryCalls>)weakSelf;
        if ([vc respondsToSelector:@selector(setStickerColor:)]) [vc setStickerColor:colors.firstObject];
    });
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class viewer = objc_getClass("IGStoryViewerViewController");
    if (IGTCanHook(viewer, @selector(updateFocusedModelItem:), @"story ads")
        && IGTCanHook(viewer, @selector(advancePastLastItemWithNavigationAction:), @"story ads")) %init(StoryViewer);

    if (IGTCanHook(objc_getClass("IGStoryFullscreenOverlayView"), @selector(layoutSubviews), @"story overlay")) %init(StoryOverlay);

    Class comments = objc_getClass("_TtC15IGStoryComments31IGStoryCommentExperimentHelpers");
    if (IGTCanHook(object_getClass(comments), @selector(storyCommentConsumptionIsEnabledWithLauncherSet:), @"hide story comments"))
        %init(StoryComments, IGStoryCommentExperimentHelpers = comments);

    Class viewers = objc_getClass("IGStoryViewersListViewController");
    if (IGTCanHook(viewers, @selector(viewDidLoad), @"viewer search")
        && IGTCanHook(viewers, @selector(viewDidLayoutSubviews), @"viewer search")
        && IGTCanHook(viewers, @selector(objectsForListAdapter:), @"viewer search")
        && IGTCanHook(viewers, @selector(storyViewersListControllerDidFinishFetchFromSource:fetchedViewersCount:success:error:), @"viewer search"))
        %init(ViewerSearch);

    if (IGTCanHook(objc_getClass("IGAudioEditorClipDurationPicker"), @selector(setMaxDuration:), @"30s music")
        && IGTCanHook(objc_getClass("IGAudioEditorClipDurationPickerContentView"), @selector(setMaxLength:), @"30s music"))
        %init(Music30);

    Class text = objc_getClass("IGStoryTextEntryViewController");
    if (IGTCanHook(text, @selector(viewDidLoad), @"text colors") && IGTCanHook(text, @selector(viewDidLayoutSubviews), @"text colors"))
        %init(TextColors);
    if (IGTCanHook(objc_getClass("IGMusicStickerEditor"), @selector(viewDidLoad), @"music colors")) %init(MusicColors);
}
