// The "GRx" page: app icon, settings lock, backups, storage, links, troubleshooting.
#import "../IGT.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Lock

static BOOL gUnlocked; // until Instagram goes to the background

void IGTUnlockSettings(void (^go)(void)) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { gUnlocked = NO; }];
    });
    LAContext *ctx = [LAContext new];
    // No passcode on the device means nothing to unlock with: never lock the user out of their settings.
    if (!IGTFlag(@"lockSettings") || gUnlocked || ![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) { go(); return; }
    [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Unlock GRx settings" reply:^(BOOL ok, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) return;
            gUnlocked = YES;
            go();
        });
    }];
}

static NSString *IGTBiometryName(void) {
    LAContext *ctx = [LAContext new];
    [ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:nil];
    return ctx.biometryType == LABiometryTypeFaceID ? @"Face ID" : ctx.biometryType == LABiometryTypeTouchID ? @"Touch ID" : @"Passcode";
}

#pragma mark - Backups

// Every GRx setting with its default, as registered from the pages (Settings.mm), without the "grx." prefix.
static NSDictionary *IGTSettingDefaults(void) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    [[NSUserDefaults.standardUserDefaults volatileDomainForName:NSRegistrationDomain] enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        if ([k hasPrefix:@"grx."]) out[[k substringFromIndex:4]] = v;
    }];
    return out;
}

static BOOL IGTSameKind(id a, id b) {
    return ([a isKindOfClass:NSNumber.class] && [b isKindOfClass:NSNumber.class])
        || ([a isKindOfClass:NSString.class] && [b isKindOfClass:NSString.class]);
}

static void IGTRestoreSettings(NSURL *url) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
    int restored = IGTApplySettings(plist);
    IGTToast(restored < 0 ? @"That isn't a GRx settings file"
             : restored ? [NSString stringWithFormat:@"Restored %d settings", restored] : @"No GRx settings in that file");
}

BOOL gIGTBulkApply;

int IGTApplySettings(id plist) {
    if (![plist isKindOfClass:NSDictionary.class]) return -1;
    // Only settings this GRx knows, with the right type: a file from another version or app can't plant junk.
    NSDictionary *defaults = IGTSettingDefaults();
    __block int restored = 0;
    gIGTBulkApply = YES;
    [(NSDictionary *)plist enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        if (![k isKindOfClass:NSString.class] || !IGTSameKind(defaults[k], v)) return;
        // Unchanged values are skipped: setting the same icon again would still show iOS's icon alert.
        if (![v isEqual:[NSUserDefaults.standardUserDefaults objectForKey:[@"grx." stringByAppendingString:k]]]) IGTSet(k, v);
        restored++;
    }];
    gIGTBulkApply = NO;
    IGTDownloadMissingAppFont(); // the App font comes back as a name; its files may not be on this install
    return restored;
}

@interface IGTRestorePicker : NSObject <UIDocumentPickerDelegate>
@end
@implementation IGTRestorePicker
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.firstObject) IGTRestoreSettings(urls.firstObject);
}
@end

static void IGTPickBackup(UINavigationController *nav) {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[ [UTType typeWithIdentifier:@"com.apple.property-list"], UTTypeData ] asCopy:YES];
    IGTRestorePicker *delegate = [IGTRestorePicker new];
    picker.delegate = delegate;
    static char kDelegateKey;
    objc_setAssociatedObject(picker, &kDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // delegate is weak
    [nav presentViewController:picker animated:YES completion:nil];
}

static void IGTResetSettings(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    gIGTBulkApply = YES;
    [IGTSettingDefaults() enumerateKeysAndObjectsUsingBlock:^(NSString *k, id def, BOOL *stop) {
        NSString *full = [@"grx." stringByAppendingString:k];
        id current = [d objectForKey:full];
        // IGTSet applies the side effects (icon, light/dark); then drop the stored copy so future defaults apply.
        if (![current isEqual:def]) IGTSet(k, def);
        [d removeObjectForKey:full];
    }];
    gIGTBulkApply = NO;
    IGTToast(@"GRx settings reset");
}

static NSArray<NSDictionary *> *IGTBackupsPage(void) {
    return @[
        @{ @"footer": @"Backups are a .plist file with every GRx setting. Restoring only reads settings this version of GRx knows.",
           @"items": @[
            @{ @"title": @"Back Up to a File", @"icon": @"square.and.arrow.up",
               @"action": [^(UINavigationController *nav) { IGTExportSettings(nav); } copy] },
            @{ @"title": @"Restore from a File", @"icon": @"square.and.arrow.down",
               @"action": [^(UINavigationController *nav) { IGTPickBackup(nav); } copy] },
        ] },
        @{ @"items": @[
            @{ @"title": @"Reset All Settings", @"icon": @"arrow.counterclockwise",
               @"action": [^(UINavigationController *nav) {
                   IGTConfirm(@"Reset every GRx setting to its default?", @"Reset", ^{ IGTResetSettings(); });
               } copy] },
        ] },
    ];
}

#pragma mark - Storage

static NSURL *IGTDir(NSSearchPathDirectory dir) {
    return [NSFileManager.defaultManager URLsForDirectory:dir inDomains:NSUserDomainMask].firstObject;
}

// shortcut: walks the folder on the main thread each time the row draws; fine for a few thousand files.
static unsigned long long IGTSize(NSURL *url) {
    NSNumber *isDir;
    [url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
    if (!isDir.boolValue) return [[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil] fileSize];
    unsigned long long total = 0;
    for (NSURL *f in [NSFileManager.defaultManager enumeratorAtURL:url includingPropertiesForKeys:@[NSURLTotalFileAllocatedSizeKey]
                                                           options:0 errorHandler:nil]) {
        NSNumber *n;
        [f getResourceValue:&n forKey:NSURLTotalFileAllocatedSizeKey error:nil];
        total += n.unsignedLongLongValue;
    }
    return total;
}

static void IGTEmpty(NSURL *url) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSNumber *isDir;
    [url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
    if (!isDir.boolValue) { [fm removeItemAtURL:url error:nil]; return; }
    for (NSURL *f in [fm contentsOfDirectoryAtURL:url includingPropertiesForKeys:nil options:0 error:nil]) [fm removeItemAtURL:f error:nil];
}

// Sizes are walked on a background queue and cached by path; the row shows "…" until its size arrives.
static NSMutableDictionary<NSString *, NSString *> *gSizes;

static void IGTMeasure(NSURL *url, void (^done)(void)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *text = [NSByteCountFormatter stringFromByteCount:IGTSize(url) countStyle:NSByteCountFormatterCountStyleFile];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gSizes) gSizes = [NSMutableDictionary dictionary];
            gSizes[url.path] = text;
            done();
        });
    });
}

static NSDictionary *IGTStorageRow(NSString *title, NSString *subtitle, NSString *icon, NSURL *url) {
    return @{ @"title": title, @"subtitle": subtitle, @"icon": icon,
              @"detail": [^{
                  NSString *cached = gSizes[url.path];
                  if (!cached) { // first draw: measure once, then redraw the page on top
                      IGTMeasure(url, ^{
                          UIViewController *top = IGTTopViewController();
                          if ([top isKindOfClass:UINavigationController.class]) [((UINavigationController *)top).topViewController viewWillAppear:NO];
                      });
                      gSizes = gSizes ?: [NSMutableDictionary dictionary];
                      gSizes[url.path] = @"…";
                  }
                  return gSizes[url.path];
              } copy],
              @"action": [^(UINavigationController *nav) {
                  IGTConfirm([NSString stringWithFormat:@"Clear %@?", title], @"Clear", ^{
                      dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                          IGTEmpty(url);
                          dispatch_async(dispatch_get_main_queue(), ^{
                              [gSizes removeObjectForKey:url.path]; // measured again on the redraw
                              [nav.topViewController viewWillAppear:NO];
                          });
                      });
                  });
              } copy] };
}

static NSArray<NSDictionary *> *IGTStoragePage(void) {
    return @[
        @{ @"footer": @"Instagram rebuilds its cache as you scroll. Clearing it frees space now; restart Instagram afterwards.",
           @"items": @[
            IGTStorageRow(@"Instagram Cache", @"Images, videos and data Instagram can download again", @"internaldrive",
                          IGTDir(NSCachesDirectory)),
            IGTStorageRow(@"Temporary Files", @"Leftovers from downloads, exports and uploads", @"clock.arrow.circlepath",
                          [NSURL fileURLWithPath:NSTemporaryDirectory()]),
            IGTStorageRow(@"GRx Log", @"Troubleshooting log, also used by Share Log", @"doc.text", IGTLogFileURL()),
        ] },
    ];
}

#pragma mark - Setup check

static NSDictionary *IGTProvisioningProfile(void) {
    NSData *data = [NSData dataWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"embedded" ofType:@"mobileprovision"]];
    if (!data) return nil;
    // The profile is a signed CMS blob with a plain XML plist inside.
    NSRange start = [data rangeOfData:[@"<?xml" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, data.length)];
    NSRange end = [data rangeOfData:[@"</plist>" dataUsingEncoding:NSUTF8StringEncoding] options:NSDataSearchBackwards range:NSMakeRange(0, data.length)];
    if (start.location == NSNotFound || end.location == NSNotFound || end.location < start.location) return nil;
    NSData *xml = [data subdataWithRange:NSMakeRange(start.location, NSMaxRange(end) - start.location)];
    id plist = [NSPropertyListSerialization propertyListWithData:xml options:0 format:NULL error:nil];
    return [plist isKindOfClass:NSDictionary.class] ? plist : nil;
}

static NSDictionary *IGTCheckRow(NSString *title, BOOL ok, NSString *detail) {
    return @{ @"title": title, @"subtitle": detail, @"icon": ok ? @"checkmark.circle" : @"exclamationmark.triangle" };
}

static NSArray<NSDictionary *> *IGTSetupCheckPage(void) {
    NSDictionary *profile = IGTProvisioningProfile();
    NSString *kind = !profile ? @"No profile: TrollStore, jailbreak or unsigned"
        : [profile[@"ProvisionsAllDevices"] boolValue] ? @"Enterprise certificate"
        : [IGTEntitlement(@"get-task-allow") boolValue] ? @"Development certificate (free or paid account)"
        : @"Distribution (ad hoc) certificate";
    NSDate *expires = profile[@"ExpirationDate"];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateStyle = NSDateFormatterMediumStyle;
    NSString *cert = profile ? [NSString stringWithFormat:@"%@\n%@ · team %@", kind, profile[@"TeamName"] ?: @"?",
                                [profile[@"TeamIdentifier"] firstObject] ?: @"?"] : kind;
    NSString *group = IGTSharedAppGroup();
    id keychain = IGTEntitlement(@"keychain-access-groups");
    NSString *keychainGroup = [keychain isKindOfClass:NSArray.class] ? [keychain firstObject] : nil;
    NSString *push = IGTEntitlement(@"aps-environment");
    NSString *version = [NSString stringWithFormat:@"GRx %s · Instagram %@ · iOS %@", GRX_VERSION,
                         NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"], UIDevice.currentDevice.systemVersion];
    return @[
        @{ @"title": @"Signing", @"items": @[
            IGTCheckRow(@"Certificate", profile != nil, cert),
            IGTCheckRow(@"Expires", !expires || expires.timeIntervalSinceNow > 0,
                        expires ? [f stringFromDate:expires] : @"Never (no provisioning profile)"),
            IGTCheckRow(@"Bundle ID", YES, NSBundle.mainBundle.bundleIdentifier ?: @"?"),
        ] },
        @{ @"title": @"Access", @"footer": @"Without an app group, GRx keeps you logged in with its own fix (General › Keep Me Logged In). "
                                            "Without push, notifications don't arrive: sign with a certificate that allows them.",
           @"items": @[
            IGTCheckRow(@"App Group", group != nil, group ?: @"None: the app and its notification extension can't share data"),
            IGTCheckRow(@"Keychain Access", keychainGroup != nil, keychainGroup ?: @"None: logins may not be saved"),
            IGTCheckRow(@"Push Notifications", push != nil, push ? [NSString stringWithFormat:@"Allowed (%@)", push] : @"Not allowed by this certificate"),
            IGTCheckRow(@"Alternate App Icons", UIApplication.sharedApplication.supportsAlternateIcons,
                        UIApplication.sharedApplication.supportsAlternateIcons ? @"Supported" : @"Not supported by this install"),
        ] },
        @{ @"title": @"GRx", @"items": @[
            IGTCheckRow(@"Hooks", gIGTHooksSkipped == 0,
                        [NSString stringWithFormat:@"%d on, %d skipped (Share Log lists them)", gIGTHooksOn, gIGTHooksSkipped]),
            IGTCheckRow(@"Versions", YES, version),
        ] },
    ];
}

#pragma mark - Page

NSArray<NSDictionary *> *IGTAboutPage(void) {
    IGTChoices icons = ^{
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"Default"]];
        NSDictionary *alt = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"][@"CFBundleAlternateIcons"];
        for (NSString *name in [alt.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
            [rows addObject:@[name, name]];
        return (NSArray *)rows;
    };
    return @[
        @{ @"items": @[
            @{ @"key": @"appIcon", @"title": @"App Icon", @"icon": @"app.dashed", @"default": @"", @"choices": icons },
        ] },
        @{ @"title": @"Settings Lock", @"items": @[
            @{ @"title": @"Lock Settings", @"icon": @"lock", @"detail": [^{ return IGTOnOff(@"lockSettings"); } copy],
               @"page": [^{ return @[
                   @{ @"footer": @"Asks for Face ID, Touch ID or your passcode before GRx settings open. It stays unlocked until "
                                  "Instagram goes to the background. Devices without a passcode can't be locked.",
                      @"items": @[
                       @{ @"key": @"lockSettings", @"title": [NSString stringWithFormat:@"Require %@", IGTBiometryName()],
                          @"icon": @"lock", @"default": @NO },
                   ] },
               ]; } copy] },
        ] },
        @{ @"title": @"Your Settings", @"footer": @"Back up GRx's settings to a file, then restore or reset them.", @"items": @[
            @{ @"title": @"Backups", @"icon": @"externaldrive.badge.icloud", @"page": [^{ return IGTBackupsPage(); } copy] },
        ] },
        @{ @"title": @"Storage", @"items": @[
            @{ @"title": @"Storage & Files", @"icon": @"folder.badge.gearshape", @"page": [^{ return IGTStoragePage(); } copy] },
            @{ @"title": @"Clear App Badge", @"icon": @"app.badge", @"action": [^(UINavigationController *nav) {
                UIApplication.sharedApplication.applicationIconBadgeNumber = 0;
                IGTToast(@"Badge cleared");
            } copy] },
        ] },
        @{ @"footer": @"Links that open an GRx screen or turn a setting on or off, for the Shortcuts app and automations.", @"items": @[
            @{ @"title": @"Shortcuts & Links", @"icon": @"link", @"page": [^{ return IGTShortcutsPage(); } copy] },
        ] },
        @{ @"title": @"Troubleshooting",
           @"footer": @"Share Log sends GRx.log (skipped hooks, feed item types) to any app, e.g. AirDrop or Notes.",
           @"items": @[
            @{ @"title": @"Setup Check", @"subtitle": @"Check how this install was signed: certificate, app group, keychain access",
               @"icon": @"stethoscope", @"page": [^{ return IGTSetupCheckPage(); } copy] },
            @{ @"key": @"launchBanner", @"title": @"Show the GRx Banner at Launch", @"default": @NO },
            @{ @"key": @"debugLogging", @"title": @"Log Screen Changes and Feed Item Types", @"default": @NO },
            @{ @"title": @"Share Log", @"icon": @"doc.text", @"action": [^(UINavigationController *nav) {
                NSURL *log = IGTLogFileURL();
                if (![NSFileManager.defaultManager fileExistsAtPath:log.path]) { IGTToast(@"No log yet"); return; }
                UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[log] applicationActivities:nil];
                share.popoverPresentationController.sourceView = nav.view;
                [nav presentViewController:share animated:YES completion:nil];
            } copy] },
        ] },
    ];
}
