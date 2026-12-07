// App-group fix for sideloading: Feather strips the app-group entitlement, so Instagram's shared
// container and shared settings (used by the app and its extensions) stop persisting: the folder comes
// back nil, and writes to a "group.…" NSUserDefaults suite are dropped. Instagram keeps which account
// is signed in there, so it shows the "Continue as …" screen on every launch. Redirect both into the
// app's own container.
#import "IGT.h"

%group AppGroups
%hook NSFileManager
- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)group {
    NSURL *url = %orig;
    if (url || !group.length || !IGTFlag(@"keychainFix")) return url;
    NSURL *library = [self URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *fallback = [[library URLByAppendingPathComponent:@"IGG-AppGroups" isDirectory:YES]
                       URLByAppendingPathComponent:group isDirectory:YES];
    [self createDirectoryAtURL:fallback withIntermediateDirectories:YES attributes:nil error:nil];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IGTLog(@"app group fix active (%@)", group); });
    return fallback;
}
%end
%end

%group GroupDefaults
%hook NSUserDefaults
- (instancetype)initWithSuiteName:(NSString *)suite {
    if (![suite hasPrefix:@"group."] || !IGTFlag(@"keychainFix")) return %orig;
    // A plain (non-group) suite lives in the app's own Library/Preferences, which always persists.
    static NSMutableSet *logged;
    if (!logged) logged = [NSMutableSet set];
    @synchronized (logged) {
        if (![logged containsObject:suite]) { [logged addObject:suite]; IGTLog(@"app group defaults redirected (%@)", suite); }
    }
    return %orig([@"igg." stringByAppendingString:suite]);
}
%end
%end

// TestFlight builds show "It's time to update Instagram beta" once a newer beta exists. It's a
// client-side update reminder (no login or security check): never present it, and if it arrives some
// other way, hide it from the first frame and close it.
@interface IGTestFlightNudge : UIViewController @end
static Class gIGTNudgeClass;

static BOOL IGTIsNudge(UIViewController *vc) {
    if ([vc isKindOfClass:UINavigationController.class]) vc = ((UINavigationController *)vc).viewControllers.firstObject;
    return gIGTNudgeClass && [vc isKindOfClass:gIGTNudgeClass] && IGTFlag(@"hideBetaNag");
}

%group BetaNagPresent
%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    if (!IGTIsNudge(vc)) return %orig;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IGTLog(@"TestFlight update screen blocked"); });
    if (completion) completion();
}
%end
%end

%group BetaNag
%hook IGTestFlightNudge
- (void)viewDidLoad {
    %orig;
    if (IGTFlag(@"hideBetaNag")) ((UIViewController *)self).view.hidden = YES;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!IGTFlag(@"hideBetaNag")) return;
    UIViewController *vc = (UIViewController *)self;
    vc.view.hidden = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IGTLog(@"TestFlight update screen hidden"); });
    dispatch_async(dispatch_get_main_queue(), ^{
        if (vc.presentingViewController) [vc dismissViewControllerAnimated:NO completion:nil];
        else if (vc.parentViewController) { [vc willMoveToParentViewController:nil]; [vc.view removeFromSuperview]; [vc removeFromParentViewController]; }
        else if (vc.navigationController.viewControllers.count > 1) [vc.navigationController popViewControllerAnimated:NO];
    });
}
%end
%end

%ctor {
    Class nudge = objc_getClass("_TtC29IGCoreRootTestFlightNagPlugin35TestFlightUpdateNudgeViewController");
    if (IGTCanHook(nudge, @selector(viewDidAppear:), @"hide beta update screen")
        && IGTCanHook(nudge, @selector(viewDidLoad), @"hide beta update screen")) {
        gIGTNudgeClass = nudge;
        %init(BetaNag, IGTestFlightNudge = nudge);
        %init(BetaNagPresent);
    }
    if (IGTCanHook(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), @"app group fix"))
        %init(AppGroups);
    if (IGTCanHook(NSUserDefaults.class, @selector(initWithSuiteName:), @"app group defaults"))
        %init(GroupDefaults);
}
