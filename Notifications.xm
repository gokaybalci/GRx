// Notifications about new Instants, silenced while Instants are hidden (Ads & Clutter › Chats). Pushes are shown by
// Instagram's notification extension, which can't read the app's settings: the app keeps a copy of the switch in the
// app group they share.
#import "IGT.h"
#import "Logic.h"
#import <UserNotifications/UserNotifications.h>

static NSString *const kSharedKey = @"grx.shared.hideInstants";

static NSUserDefaults *IGTSharedDefaults(void) {
    NSString *group = IGTSharedAppGroup();
    return group ? [[NSUserDefaults alloc] initWithSuiteName:group] : nil;
}

static BOOL IGTIsInstants(UNNotificationContent *content) {
    id category = content.userInfo[@"c"], link = content.userInfo[@"ig"];
    return IGTIsInstantsPush([category isKindOfClass:NSString.class] ? [category UTF8String] : NULL,
                             [link isKindOfClass:NSString.class] ? [link UTF8String] : NULL);
}

// iOS only lets an extension drop a push with Apple's filtering entitlement. Without it the push arrives quietly
// (no banner, sound or screen wake) and is then taken out of Notification Center, retrying until it's listed.
static void IGTRemoveInstants(void) {
    [NSProcessInfo.processInfo performExpiringActivityWithReason:@"grx.instants" usingBlock:^(BOOL expired) {
        __block BOOL removed = NO;
        for (int i = 0; i < 6 && !expired && !removed; i++) {
            [NSThread sleepForTimeInterval:0.5];
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
            [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *all) {
                NSMutableArray *ids = [NSMutableArray array];
                for (UNNotification *n in all) if (IGTIsInstants(n.request.content)) [ids addObject:n.request.identifier];
                if (ids.count) { [center removeDeliveredNotificationsWithIdentifiers:ids]; removed = YES; }
                dispatch_semaphore_signal(done);
            }];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)));
        }
        if (removed) [NSThread sleepForTimeInterval:0.5]; // the removal is asynchronous too
        if (!expired) IGTLog(@"instants notification %@", removed ? @"removed" : @"silenced, not found to remove");
    }];
}

%group InstantsPush
%hook FBNotificationService
- (void)didReceiveNotificationRequest:(UNNotificationRequest *)request withContentHandler:(void (^)(UNNotificationContent *))handler {
    if (!IGTIsInstants(request.content) || ![IGTSharedDefaults() boolForKey:kSharedKey]) return %orig;
    if ([IGTEntitlement(@"com.apple.developer.usernotifications.filtering") boolValue]) { handler([UNNotificationContent new]); return; }
    UNMutableNotificationContent *quiet = [request.content mutableCopy];
    quiet.sound = nil;
    quiet.badge = nil;
    quiet.interruptionLevel = UNNotificationInterruptionLevelPassive;
    handler(quiet);
    IGTRemoveInstants();
}
%end
%end

static void IGTShareInstantsSwitch(void) { [IGTSharedDefaults() setBool:IGTFlag(@"hideInstantsStack") forKey:kSharedKey]; }

%ctor {
    if (IGTIsExtension()) {
        if (IGTCanHook(objc_getClass("FBNotificationService"), @selector(didReceiveNotificationRequest:withContentHandler:), @"Instants notifications"))
            %init(InstantsPush);
        return;
    }
    IGTShareInstantsSwitch();
    [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *n) { IGTShareInstantsSwitch(); }];
}
