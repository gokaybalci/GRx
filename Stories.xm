// Story viewer: download and mark-seen buttons, and skipping sponsored stories.
#import "IGT.h"

@interface IGStoryViewerViewController : UIViewController @end

static const NSInteger kStoryButtonsTag = 0x16C1;
static const NSInteger kEyeButtonTag = 0x16C2;

// The story item is either an IGMedia itself or a wrapper exposing -media.
static id IGTStoryMedia(id item) {
    Class media = objc_getClass("IGMedia");
    if ([item isKindOfClass:media]) return item;
    return [item respondsToSelector:@selector(media)] ? [item media] : nil;
}

// 458 story ads may be wrapper types (like feed's IGAdItem) without isSponsored; also check sponsoredPostInfo and the class name.
static BOOL IGTStoryIsAd(id o) {
    if (!o) return NO;
    if ([o respondsToSelector:@selector(isSponsored)] && [o isSponsored]) return YES;
    if ([o respondsToSelector:@selector(sponsoredPostInfo)] && [o sponsoredPostInfo]) return YES;
    NSString *name = NSStringFromClass([o class]);
    return [name rangeOfString:@"AdItem"].location != NSNotFound || [name rangeOfString:@"Sponsored"].location != NSNotFound;
}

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

static void IGTUpdateStoryButtons(UIViewController *vc) {
    UIView *root = vc.view;
    UIStackView *stack = (UIStackView *)[root viewWithTag:kStoryButtonsTag];
    if (!stack) {
        __weak UIViewController *weakVC = vc;
        UIButton *download = IGTPillButton(@"Download story", ^{
            id item = [weakVC respondsToSelector:@selector(currentStoryItem)] ? [(id<IGTMediaLike>)weakVC currentStoryItem] : nil;
            IGTDownloadMedia(IGTStoryMedia(item));
        });
        [download.widthAnchor constraintEqualToConstant:44].active = YES;
        [download.heightAnchor constraintEqualToConstant:44].active = YES;
        UIButton *eye = IGTStoryButton(@"eye.fill", @"Mark story seen", ^{ IGTMarkCurrentStorySeen(NO); });
        eye.tag = kEyeButtonTag;
        stack = [[UIStackView alloc] initWithArrangedSubviews:@[download, eye]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 8;
        stack.tag = kStoryButtonsTag;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:stack];
        // Right edge, below the progress bar and the close/more buttons.
        [stack.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-8].active = YES;
        [stack.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:72].active = YES;
    }
    stack.hidden = !IGTFlag(@"storyButtons");
    [stack viewWithTag:kEyeButtonTag].hidden = !IGTFlag(@"noStorySeen");
    [root bringSubviewToFront:stack];
}

%group StoryViewer
%hook IGStoryViewerViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    IGTUpdateStoryButtons(self);
}

- (void)updateFocusedModelItem:(id)item {
    %orig;
    if (!IGTHideAds(@"hideStoryAds")) return;
    id media = IGTStoryMedia(item);
    BOOL sponsored = IGTStoryIsAd(item) || IGTStoryIsAd(media);
    static NSMutableSet *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *type = [NSString stringWithFormat:@"%@/%@", [item class], [media class]];
    if (![logged containsObject:type]) { [logged addObject:type]; IGTLog(@"story item type: %@%@", type, sponsored ? @" (ad)" : @""); }
    if (!sponsored || ![self respondsToSelector:@selector(advancePastLastItemWithNavigationAction:)]) return;
    IGTLog(@"skipping sponsored story");
    __weak id weakSelf = self;
    // shortcut: navigation action 0 is a guess at "automatic"; check the log if ads still show.
    dispatch_async(dispatch_get_main_queue(), ^{ [(id<IGTMediaLike>)weakSelf advancePastLastItemWithNavigationAction:0]; });
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class viewer = objc_getClass("IGStoryViewerViewController");
    if (IGTCanHook(viewer, @selector(viewDidAppear:), @"story buttons")
        && IGTCanHook(viewer, @selector(updateFocusedModelItem:), @"story ads")
        && IGTCanHook(viewer, @selector(advancePastLastItemWithNavigationAction:), @"story ads")) %init(StoryViewer);
}
