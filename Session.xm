// App-group fix for sideloading: Feather strips the app-group entitlement, so Instagram's shared
// container and shared settings (used by the app and its extensions) stop persisting: the folder comes
// back nil, and writes to a "group.…" NSUserDefaults suite are dropped. Instagram keeps which account
// is signed in there, so it shows the "Continue as …" screen on every launch. Redirect both into the
// app group the signing does grant, which the notification extension shares (it needs the login to
// show message text); with no group granted, into the app's own container.
#import "IGT.h"

%group AppGroups
%hook NSFileManager
- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)group {
    NSURL *url = %orig;
    NSString *shared = IGTSharedAppGroup();
    if (url || !group.length || [group isEqualToString:shared] || !IGTKeychainFixOn()) return url;
    // Instagram asks for its containers very often; the folder work below only needs to happen once per group.
    static NSMutableDictionary<NSString *, NSURL *> *done;
    @synchronized (NSFileManager.class) {
        if (!done) done = [NSMutableDictionary dictionary];
        if (done[group]) return done[group];
    }
    NSURL *library = [self URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *appOnly = [[library URLByAppendingPathComponent:@"GRx-AppGroups" isDirectory:YES]
                      URLByAppendingPathComponent:group isDirectory:YES];
    NSURL *base = shared ? %orig(shared) : nil;
    NSURL *fallback = base ? [[base URLByAppendingPathComponent:@"GRx-AppGroups" isDirectory:YES]
                              URLByAppendingPathComponent:group isDirectory:YES] : appOnly;
    [self createDirectoryAtURL:fallback withIntermediateDirectories:YES attributes:nil error:nil];
    // Before 0.7.17 this lived in the app's own container; move it over (item by item, in case the
    // extension already started the shared folder) so the login stays.
    if (base && [self fileExistsAtPath:appOnly.path]) {
        for (NSString *name in [self contentsOfDirectoryAtPath:appOnly.path error:nil]) {
            NSURL *to = [fallback URLByAppendingPathComponent:name];
            NSError *err;
            if (![self fileExistsAtPath:to.path] && ![self moveItemAtURL:[appOnly URLByAppendingPathComponent:name] toURL:to error:&err])
                IGTLog(@"app group move failed: %@", err);
        }
        [self removeItemAtURL:appOnly error:nil];
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IGTLog(@"app group fix active (%@)", group); });
    @synchronized (NSFileManager.class) { done[group] = fallback; }
    return fallback;
}
%end
%end

%group GroupDefaults
%hook NSUserDefaults
- (instancetype)initWithSuiteName:(NSString *)suite {
    NSString *shared = IGTSharedAppGroup();
    if (![suite hasPrefix:@"group."] || [suite isEqualToString:shared] || !IGTKeychainFixOn()) return %orig;
    // A plain (non-group) suite lives in the app's own Library/Preferences, which always persists.
    static NSMutableSet *logged;
    if (!logged) logged = [NSMutableSet set];
    @synchronized (logged) {
        if (![logged containsObject:suite]) { [logged addObject:suite]; IGTLog(@"app group defaults redirected (%@)", suite); }
    }
    NSString *appOnly = [@"grx." stringByAppendingString:suite];
    if (!shared) return %orig(appOnly);
    // shortcut: every Instagram group suite shares one domain; split it if their keys ever collide.
    NSUserDefaults *d = %orig(shared);
    NSString *migrated = [@"grx.migrated." stringByAppendingString:suite];
    if (d && !IGTIsExtension() && ![d boolForKey:migrated]) { // copy what was kept app-only before 0.7.17
        NSDictionary *old = [NSUserDefaults.standardUserDefaults persistentDomainForName:appOnly];
        for (NSString *key in old) if (![d objectForKey:key]) [d setObject:old[key] forKey:key];
        [d setBool:YES forKey:migrated];
    }
    return d;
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
    if (IGTCanHook(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), @"app group fix"))
        %init(AppGroups);
    if (IGTCanHook(NSUserDefaults.class, @selector(initWithSuiteName:), @"app group defaults"))
        %init(GroupDefaults);
    if (IGTIsExtension()) return;
    Class nudge = objc_getClass("_TtC29IGCoreRootTestFlightNagPlugin35TestFlightUpdateNudgeViewController");
    if (IGTCanHook(nudge, @selector(viewDidAppear:), @"hide beta update screen")
        && IGTCanHook(nudge, @selector(viewDidLoad), @"hide beta update screen")) {
        gIGTNudgeClass = nudge;
        %init(BetaNag, IGTestFlightNudge = nudge);
        %init(BetaNagPresent);
    }
}
