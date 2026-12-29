// The "Account" page: a GRx account on the grx-repo server (its api/) keeps a copy of your
// settings and Profile Analyzer's follower scans, so another install can restore them. Nothing is sent until you log in. The session token lives in
// the Keychain; the settings payload is IGTSettingsSnapshot() and restoring goes through IGTApplySettings().
#import "../IGT.h"
#import <Security/Security.h>

static NSString *const kService = @"grx.account";

#pragma mark - Session (Keychain)

static NSDictionary *IGTSessionQuery(void) {
    return @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: kService };
}

// @{username, token} or nil. Cached: the main menu asks on every draw.
static NSDictionary *gSession;
static BOOL gSessionLoaded;

static NSDictionary *IGTSession(void) {
    if (gSessionLoaded) return gSession;
    gSessionLoaded = YES;
    NSMutableDictionary *q = [IGTSessionQuery() mutableCopy];
    q[(__bridge id)kSecReturnAttributes] = @YES;
    q[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) == errSecSuccess) {
        NSDictionary *item = CFBridgingRelease(result);
        NSString *token = [[NSString alloc] initWithData:item[(__bridge id)kSecValueData] encoding:NSUTF8StringEncoding];
        NSString *user = item[(__bridge id)kSecAttrAccount];
        if (token.length && user.length) gSession = @{ @"username": user, @"token": token };
    }
    return gSession;
}

// When the account last saved, from any install: the server's "updated" (unix time), @0 for no save yet, nil until it answers.
static NSNumber *gLastSaved;
static BOOL gLastSavedAsked; // once per session: the main menu builds the Account page on every draw

static void IGTSaveSession(NSString *username, NSString *token) {
    gLastSaved = nil; // belonged to the old session
    gLastSavedAsked = NO;
    SecItemDelete((__bridge CFDictionaryRef)IGTSessionQuery());
    gSession = nil;
    gSessionLoaded = YES;
    if (!token) return;
    NSMutableDictionary *item = [IGTSessionQuery() mutableCopy];
    item[(__bridge id)kSecAttrAccount] = username;
    item[(__bridge id)kSecValueData] = [token dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) IGTLog(@"account: keychain save failed: %d", (int)status);
    gSession = @{ @"username": username, @"token": token }; // still logged in for this launch if the save failed
}

NSString *IGTAccountName(void) { return IGTSession()[@"username"]; }

#pragma mark - Server

static NSString *IGTAccountServer(void) {
    NSString *s = [@GRX_ACCOUNT_SERVER stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    return [s hasPrefix:@"https://"] ? s : nil; // never send a password or settings over plain http
}

// Calls api/<path> with an optional JSON body; `done` runs on the main queue with the JSON reply, or an error
// message for the user. A 401 on a logged-in call means the session is gone: log out here too.
static void IGTAPI(NSString *method, NSString *path, id body, void (^done)(NSDictionary *reply, NSString *error)) {
    NSString *server = IGTAccountServer();
    if (!server) { done(nil, @"This GRx build has no account server"); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@/api/%@", server, path]]];
    req.HTTPMethod = method;
    req.timeoutInterval = 20;
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSString *token = IGTSession()[@"token"];
    if (token) [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    if (body) {
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [resp isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *reply = [json isKindOfClass:NSDictionary.class] ? json : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) { done(nil, err.localizedDescription); return; }
            if (code == 200) { done(reply ?: @{}, nil); return; }
            if (code == 401 && token) IGTSaveSession(nil, nil);
            NSString *message = [reply[@"error"] isKindOfClass:NSString.class] ? reply[@"error"]
                : code == 404 ? @"The GRx server doesn't have accounts yet" : [NSString stringWithFormat:@"Server error %ld", (long)code];
            done(nil, message);
        });
    }] resume];
}

// Security and storage-fix switches stay per install: a server (or a stolen session) must not be able to turn them off.
static BOOL IGTAccountLocalOnly(NSString *key) {
    return [@[@"lockSettings", @"keychainFix"] containsObject:key] || IGTIsPerAccountKey(key); // per-account: this phone only
}

// Settings that sync: what the export holds, minus anything JSON can't carry.
static NSDictionary *IGTAccountPayload(void) {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    [IGTSettingsSnapshot() enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        if (IGTAccountLocalOnly(k)) return;
        if ([v isKindOfClass:NSString.class] || [v isKindOfClass:NSNumber.class]) settings[k] = v;
    }];
    return @{ @"settings": settings, @"grx": @GRX_VERSION };
}

static void IGTReload(UINavigationController *nav) { [nav.topViewController viewWillAppear:NO]; }

// The server's "updated" this install last saved or restored. Not a settings row, so it never syncs; a reinstall clears it.
static NSString *const kAppliedKey = @"grx.accountApplied";
static void IGTSetApplied(NSNumber *updated) { [NSUserDefaults.standardUserDefaults setObject:updated forKey:kAppliedKey]; }

static NSString *IGTLastSaved(void) {
    // Only while the settings screen is up: the menu is also built at launch (defaults) and per search keystroke.
    if (!gLastSavedAsked && [IGTTopViewController() isKindOfClass:NSClassFromString(@"IGTSettingsNav")]) {
        gLastSavedAsked = YES;
        IGTAPI(@"GET", @"settings", nil, ^(NSDictionary *reply, NSString *error) {
            if (error) return;
            gLastSaved = [reply[@"updated"] isKindOfClass:NSNumber.class] ? reply[@"updated"] : @0;
            UIViewController *top = IGTTopViewController();
            if ([top isKindOfClass:UINavigationController.class]) IGTReload((UINavigationController *)top);
        });
    }
    if (!gLastSaved) return nil;
    if (!gLastSaved.doubleValue) return @"No saves yet";
    return [@"Last saved " stringByAppendingString:[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:gLastSaved.doubleValue]
        dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
}

static void IGTUpload(BOOL quiet, UINavigationController *nav) {
    if (!IGTSession()) return;
    if (!quiet) IGTAccountSaveFollows();
    IGTAPI(@"PUT", @"settings", IGTAccountPayload(), ^(NSDictionary *reply, NSString *error) {
        if (error) IGTLog(@"account: save failed: %@", error);
        else IGTSetApplied(gLastSaved = [reply[@"updated"] isKindOfClass:NSNumber.class] ? reply[@"updated"] : @(NSDate.date.timeIntervalSince1970));
        if (nav) IGTReload(nav);
        if (error || !quiet) IGTToast(error ? [@"Couldn't save settings: " stringByAppendingString:error] : @"Settings saved to your account");
    });
}

// Follower scans go to their own api/follows blob: up to a few MB, so only after a scan or a manual save.
void IGTAccountSaveFollows(void) {
    if (!IGTSession() || !IGTFollowScanCount()) return;
    IGTAPI(@"PUT", @"follows", IGTFollowData(), ^(NSDictionary *reply, NSString *error) {
        if (error) IGTLog(@"account: follows save failed: %@", error);
    });
}

static BOOL gRestoring; // applying the account's settings must not upload them straight back

// Automatic (after logging in, and on launch): only when the account has a save this install hasn't applied, and quietly unless it restores.
static void IGTRestore(BOOL automatic) {
    if (automatic && !IGTSession()) return;
    IGTAPI(@"GET", @"settings", nil, ^(NSDictionary *reply, NSString *error) {
        NSNumber *updated = [reply[@"updated"] isKindOfClass:NSNumber.class] ? reply[@"updated"] : nil;
        if (automatic && (error || updated.doubleValue <= [NSUserDefaults.standardUserDefaults doubleForKey:kAppliedKey])) return;
        if (error) { IGTToast(error); return; }
        NSDictionary *payload = reply[@"settings"];
        if (![payload isKindOfClass:NSDictionary.class]) { if (!automatic) IGTToast(@"No settings saved in this account yet"); return; }
        if (updated) IGTSetApplied(gLastSaved = updated);
        NSMutableDictionary *settings = [payload[@"settings"] isKindOfClass:NSDictionary.class] ? [payload[@"settings"] mutableCopy] : nil;
        for (NSString *k in settings.allKeys) if (IGTAccountLocalOnly(k)) [settings removeObjectForKey:k];
        gRestoring = YES;
        int restored = IGTApplySettings(settings);
        gRestoring = NO;
        if (automatic && restored > 0) IGTToast([NSString stringWithFormat:@"Restored %d settings from your GRx account", restored]);
        else if (!automatic) IGTToast(restored > 0 ? [NSString stringWithFormat:@"Restored %d settings", restored] : @"No GRx settings in this account");
        if (!automatic) return;
        IGTAPI(@"GET", @"follows", nil, ^(NSDictionary *reply, NSString *error) {
            NSDictionary *follows = reply[@"follows"];
            if ([follows isKindOfClass:NSDictionary.class] && !IGTFollowScanRunning()) IGTReplaceFollowData(follows);
        });
    });
    if (automatic) return; // follows come with the settings above
    IGTAPI(@"GET", @"follows", nil, ^(NSDictionary *reply, NSString *error) {
        NSDictionary *follows = reply[@"follows"];
        if ([follows isKindOfClass:NSDictionary.class] && !IGTFollowScanRunning()) IGTReplaceFollowData(follows);
    });
}

// Auto-save: one upload 3 s after the last change. Turning auto-save off uploads once too, so the account keeps it off.
__attribute__((constructor)) static void IGTAccountInit(void) {
    if (IGTIsExtension()) return;
    static NSUInteger generation;
    [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) {
        if (gRestoring || !IGTSession() || (!IGTFlag(@"accountAutoSync") && ![n.object isEqual:@"accountAutoSync"])) return;
        NSUInteger mine = ++generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (mine == generation) IGTUpload(YES, nil);
        });
    }];
    // A new install (or one another phone saved over) picks up the account's latest save once Instagram is up.
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ IGTRestore(YES); });
    }];
}

#pragma mark - Page

// Asks for a username and password (twice for a new account), then logs in or signs up.
static void IGTAskCredentials(UINavigationController *nav, BOOL signup) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:signup ? @"Create a GRx Account" : @"Log In to GRx"
        message:signup ? @"Usernames are 3 to 32 letters, numbers, _ or . Passwords need 8 characters or more." : nil
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Username";
        f.autocapitalizationType = UITextAutocapitalizationTypeNone;
        f.autocorrectionType = UITextAutocorrectionTypeNo;
        f.textContentType = UITextContentTypeUsername;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Password";
        f.secureTextEntry = YES;
        f.textContentType = signup ? UITextContentTypeNewPassword : UITextContentTypePassword;
    }];
    if (signup) [alert addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Password again";
        f.secureTextEntry = YES;
        f.textContentType = UITextContentTypeNewPassword;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weak = alert;
    [alert addAction:[UIAlertAction actionWithTitle:signup ? @"Create" : @"Log In" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSArray<UITextField *> *fields = weak.textFields;
        NSString *user = [fields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString ?: @"";
        NSString *password = fields[1].text ?: @"";
        if (signup && ![password isEqualToString:fields[2].text ?: @""]) { IGTToast(@"The passwords don't match"); return; }
        IGTAPI(@"POST", signup ? @"signup" : @"login", @{ @"username": user, @"password": password }, ^(NSDictionary *reply, NSString *error) {
            NSString *token = reply[@"token"], *name = reply[@"username"];
            if (error || ![token isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class]) { IGTToast(error ?: @"Unexpected reply"); return; }
            IGTSaveSession(name, token);
            IGTToast([NSString stringWithFormat:@"Logged in as %@", name]);
            IGTReload(nav);
            IGTRestore(YES);
        });
    }]];
    [nav presentViewController:alert animated:YES completion:nil];
}

NSArray<NSDictionary *> *IGTAccountPage(void) {
    NSString *server = IGTAccountServer();
    if (!server) return @[ @{ @"footer": @"This GRx build has no account server. Build it with GRX_ACCOUNT_SERVER "
                                          "set to the grx server's https address.", @"items": @[] } ];
    NSString *host = [NSURL URLWithString:server].host ?: server;
    NSString *user = IGTAccountName();
    if (!user) return @[
        @{ @"footer": [NSString stringWithFormat:@"A GRx account keeps a copy of your GRx settings and follower scans on %@, so you can restore them "
                                                   "on another install. Nothing is sent until you log in.", host],
           @"items": @[
            @{ @"title": @"Log In", @"icon": @"person.crop.circle",
               @"action": [^(UINavigationController *nav) { IGTAskCredentials(nav, NO); } copy] },
            @{ @"title": @"Create Account", @"icon": @"person.crop.circle.badge.plus",
               @"action": [^(UINavigationController *nav) { IGTAskCredentials(nav, YES); } copy] },
        ] },
    ];
    return @[
        @{ @"title": [NSString stringWithFormat:@"Logged in as %@", user],
           @"footer": @"Saving replaces what your account had. Restoring replaces this install's GRx settings and follower scans. Follower scans also save after each scan.",
           @"items": @[
            [NSDictionary dictionaryWithObjectsAndKeys:@"Save Settings to Account", @"title", @"icloud.and.arrow.up", @"icon",
                [^(UINavigationController *nav) { IGTUpload(NO, nav); } copy], @"action", IGTLastSaved(), @"subtitle", nil], // no subtitle until the server answers
            @{ @"title": @"Restore from Account", @"icon": @"icloud.and.arrow.down",
               @"action": [^(UINavigationController *nav) {
                   IGTConfirm(@"Replace this install's GRx settings and follower scans with your account's?", @"Restore", ^{ IGTRestore(NO); });
               } copy] },
        ] },
        @{ @"footer": @"Saves to your account a few seconds after you change a setting.", @"items": @[
            @{ @"key": @"accountAutoSync", @"title": @"Save Changes Automatically", @"icon": @"arrow.triangle.2.circlepath", @"default": @NO },
        ] },
        @{ @"footer": [NSString stringWithFormat:@"Server: %@", host], @"items": @[
            @{ @"title": @"Log Out", @"icon": @"rectangle.portrait.and.arrow.right", @"action": [^(UINavigationController *nav) {
                IGTConfirm(@"Log out of your GRx account? Your settings stay on this install.", @"Log Out", ^{
                    IGTAPI(@"POST", @"logout", nil, ^(NSDictionary *reply, NSString *error) {}); // best effort: forget it here either way
                    IGTSaveSession(nil, nil);
                    IGTToast(@"Logged out");
                    IGTReload(nav);
                });
            } copy] },
        ] },
    ];
}
