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

%ctor {
    if (IGTCanHook(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), @"app group fix"))
        %init(AppGroups);
    if (IGTCanHook(NSUserDefaults.class, @selector(initWithSuiteName:), @"app group defaults"))
        %init(GroupDefaults);
}
