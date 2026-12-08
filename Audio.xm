// Download button on the audio page (reached from a post's, story's or reel's audio; verified in 458.0.0).
#import "IGT.h"

static char kAudioButtonKey;

%group AudioPage
%hook IGAudioPageViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    UIButton *button = objc_getAssociatedObject(vc, &kAudioButtonKey);
    if (!IGTFlag(@"audioDownloadButton")) { button.hidden = YES; return; }
    if (!button) {
        __weak UIViewController *weakVC = vc;
        button = IGTPillButton(@"Download audio", ^{
            id asset = IGTSafeValue(weakVC, @"audioAsset"); // IGSundialMusicAsset or IGSundialOriginalAudioAsset
            id url = IGTSafeValue(asset, @"audioFileUrl");
            id title = IGTSafeValue(asset, @"title");
            IGTLog(@"audio download: %@ %@", [asset class], url);
            IGTDownloadAudio([url isKindOfClass:NSURL.class] ? url : nil, [title isKindOfClass:NSString.class] ? title : nil);
        });
        objc_setAssociatedObject(vc, &kAudioButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [vc.view addSubview:button];
    }
    button.hidden = NO;
    // Right edge, under the navigation bar's buttons.
    button.frame = CGRectMake(vc.view.bounds.size.width - 52, vc.view.safeAreaInsets.top + 56, 36, 36);
    [vc.view bringSubviewToFront:button];
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGAudioPageViewController"), @selector(viewDidLayoutSubviews), @"audio download"))
        %init(AudioPage);
}
