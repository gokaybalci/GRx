// Screen logging and confirmations. Hook targets verified against Instagram 457.0.0 (README "Hook map").
#import "IGT.h"

@interface IGHomeMainFeedViewController : UIViewController @end
@interface IGTabBarController : UIViewController @end
@interface IGStoryViewerViewController : UIViewController @end
@interface IGDirectThreadViewController : UIViewController @end
@interface IGFeedItemUFICell : UIView @end
@interface IGSundialViewerVerticalUFI : UIView @end
@interface IGStoryLikesInteractionControllingImpl : NSObject @end
@interface IGDirectThreadCallButtonsCoordinator : NSObject @end
@interface IGAppDelegate : UIResponder @end

%group Feed
%hook IGHomeMainFeedViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (IGTFlag(@"debugLogging")) IGTLog(@"home feed appeared");
}
%end
%end

%group Tabs
%hook IGTabBarController
- (void)tabBar:(id)tabBar didInternallySelectItemAtIndex:(NSInteger)index {
    %orig;
    if (IGTFlag(@"debugLogging")) IGTLog(@"tab selected: %ld", (long)index);
}
%end
%end

%group Stories
%hook IGStoryViewerViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (IGTFlag(@"debugLogging")) IGTLog(@"story viewer appeared");
}
%end
%end

%group Direct
%hook IGDirectThreadViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (IGTFlag(@"debugLogging")) IGTLog(@"DM thread appeared");
}
%end
%end

%group FeedConfirm
%hook IGFeedItemUFICell
- (void)UFIButtonBarDidTapOnLike:(id)bar {
    if (!IGTFlag(@"confirmLikes")) { %orig; return; }
    IGTConfirm(@"Like / unlike this post?", @"Confirm", ^{ %orig; });
}
- (void)UFIButtonBarDidTapOnRepost:(id)bar {
    if (!IGTFlag(@"confirmReposts")) { %orig; return; }
    IGTConfirm(@"Repost this post?", @"Repost", ^{ %orig; });
}
%end
%end

%group ReelConfirm
%hook IGSundialViewerVerticalUFI
- (void)didTapLikeButton {
    if (!IGTFlag(@"confirmReelLikes")) { %orig; return; }
    IGTConfirm(@"Like / unlike this reel?", @"Confirm", ^{ %orig; });
}
%end
%end

%group StoryConfirm
%hook IGStoryLikesInteractionControllingImpl
- (void)handleStoryLikeTapWith:(id)arg {
    void (^like)(void) = ^{
        %orig;
        if (IGTFlag(@"markSeenOnStoryLike")) IGTMarkCurrentStorySeen(YES);
    };
    if (IGTFlag(@"confirmStoryLikes")) IGTConfirm(@"Like / unlike this story?", @"Confirm", like);
    else like();
}
%end
%end

%group CallConfirm
%hook IGDirectThreadCallButtonsCoordinator
- (void)_didTapButtonWithCallType:(NSInteger)type tapSource:(NSInteger)source {
    BOOL video = type == 0; // 0 video, 1 audio (from _didTapVideoButton / _didTapAudioButton in 458)
    if (!IGTFlag(video ? @"confirmVideoCalls" : @"confirmCalls")) { %orig; return; }
    IGTConfirm(video ? @"Start a video call?" : @"Start an audio call?", @"Call", ^{ %orig; });
}
%end
%end

// Instagram is portrait, but while an alert is up it asks the screen under the alert, which usually falls back to
// UIKit's default and allows landscape. Keep the screen the way it is until the alert closes (Instagram's alerts too).
%group AlertRotation
%hook IGAppDelegate
- (UIInterfaceOrientationMask)application:(UIApplication *)app supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    UIInterfaceOrientationMask allowed = %orig;
    if (![IGTTopViewController() isKindOfClass:UIAlertController.class]) return allowed;
    UIInterfaceOrientationMask now = allowed & (1 << IGTKeyWindow().windowScene.interfaceOrientation);
    return now ?: allowed; // never an empty mask: UIKit throws on it
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class feed = objc_getClass("_TtC14IGHomeMainFeed28IGHomeMainFeedViewController"); // Swift class
    if (IGTCanHook(feed, @selector(viewDidAppear:), @"feed")) %init(Feed, IGHomeMainFeedViewController = feed);
    if (IGTCanHook(objc_getClass("IGTabBarController"), @selector(tabBar:didInternallySelectItemAtIndex:), @"tab bar")) %init(Tabs);
    if (IGTCanHook(objc_getClass("IGStoryViewerViewController"), @selector(viewDidAppear:), @"stories")) %init(Stories);
    if (IGTCanHook(objc_getClass("IGDirectThreadViewController"), @selector(viewDidAppear:), @"DMs")) %init(Direct);

    Class ufi = objc_getClass("IGFeedItemUFICell");
    if (IGTCanHook(ufi, @selector(UFIButtonBarDidTapOnLike:), @"like confirm")
        && IGTCanHook(ufi, @selector(UFIButtonBarDidTapOnRepost:), @"repost confirm")) %init(FeedConfirm);

    Class reelUFI = objc_getClass("_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI");
    if (IGTCanHook(reelUFI, @selector(didTapLikeButton), @"reel like confirm")) // reel reposts are confirmed in Reels.xm
        %init(ReelConfirm, IGSundialViewerVerticalUFI = reelUFI);

    Class storyLikes = objc_getClass("_TtC22IGStoryLikesController38IGStoryLikesInteractionControllingImpl");
    if (IGTCanHook(storyLikes, @selector(handleStoryLikeTapWith:), @"story like confirm"))
        %init(StoryConfirm, IGStoryLikesInteractionControllingImpl = storyLikes);

    if (IGTCanHook(objc_getClass("IGDirectThreadCallButtonsCoordinator"), @selector(_didTapButtonWithCallType:tapSource:), @"call confirm"))
        %init(CallConfirm);

    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone // Instagram does rotate on iPad
        && IGTCanHook(objc_getClass("IGAppDelegate"), @selector(application:supportedInterfaceOrientationsForWindow:), @"alert rotation"))
        %init(AlertRotation);
}
