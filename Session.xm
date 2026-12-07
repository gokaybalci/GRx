// App-group fix for sideloading: Feather strips the app-group entitlement, so Instagram's shared
// container (used by the app and its extensions) comes back nil and whatever it keeps there is lost
// between launches. Give it a private folder inside the app's own container instead.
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

%ctor {
    if (IGTCanHook(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), @"app group fix"))
        %init(AppGroups);
}
