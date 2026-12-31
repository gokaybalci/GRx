// Unfollower tracker. Once a day, while Instagram is open, GRx loads your own Followers and Following
// lists through Instagram's own list loader (your normal login, one page every few seconds), and
// compares each complete list with the previous one. Lists over kIGTFollowLimit are skipped: loading
// them would take too long and trip Instagram's rate limits. Data stays in Documents/GRx-follows-<your pk>.json,
// one file per Instagram account on this phone.
#import "IGT.h"

static const NSUInteger kIGTFollowLimit = 10000;
static NSMutableDictionary *gFollows; // main thread only

// Instagram's account ids are digits; anything else never becomes a file name or the current account.
static BOOL IGTIsPK(id pk) {
    return [pk isKindOfClass:NSString.class] && [pk length]
        && [pk rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound;
}

static NSURL *IGTFollowsFileFor(NSString *pk) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [docs URLByAppendingPathComponent:pk.length ? [NSString stringWithFormat:@"GRx-follows-%@.json", pk] : @"GRx-follows.json"];
}

// The current account's file. Before 0.9.51 one file held every account's lists: the first account seen takes it
// over, and IGTCommitScan won't compare it with a scan of an account it can't tell is the same.
static NSURL *IGTFollowsFile(void) {
    NSURL *mine = IGTFollowsFileFor([NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"]), *legacy = IGTFollowsFileFor(nil);
    if (![mine isEqual:legacy] && ![NSFileManager.defaultManager fileExistsAtPath:mine.path])
        [NSFileManager.defaultManager moveItemAtURL:legacy toURL:mine error:nil];
    return mine;
}

static NSMutableDictionary *IGTFollowsData(void) {
    if (!gFollows) {
        NSData *raw = [NSData dataWithContentsOfURL:IGTFollowsFile()];
        id json = raw ? [NSJSONSerialization JSONObjectWithData:raw options:NSJSONReadingMutableContainers error:nil] : nil;
        gFollows = [json isKindOfClass:NSMutableDictionary.class] ? json : [NSMutableDictionary dictionary];
    }
    return gFollows;
}

static void IGTSaveFollows(void) {
    NSData *raw = [NSJSONSerialization dataWithJSONObject:IGTFollowsData() options:0 error:nil];
    [raw writeToURL:IGTFollowsFile() atomically:YES];
}

void IGTResetFollowData(void) {
    gFollows = [NSMutableDictionary dictionary];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"grx.followScanDone"];
    [NSFileManager.defaultManager removeItemAtURL:IGTFollowsFile() error:nil];
}

static NSString *IGTNow(void) {
    NSISO8601DateFormatter *f = [NSISO8601DateFormatter new];
    return [f stringFromDate:NSDate.date];
}

// Entry for "Followers" or "Following", whichever list type it was recorded under.
NSDictionary *IGTFollowList(NSString *name) {
    for (NSDictionary *entry in IGTFollowsData().allValues)
        if ([entry isKindOfClass:NSDictionary.class] && [entry[@"name"] isEqualToString:name]) return entry;
    return nil;
}

// A user's profile picture URL as a string: 458's IGUser has profilePicURLString; older builds had profilePicURL.
NSString *IGTProfilePicURL(id user) {
    id url = IGTSafeValue(user, @"profilePicURLString") ?: IGTSafeValue(user, @"profilePicURL");
    if ([url isKindOfClass:NSURL.class]) url = [url absoluteString];
    return [url isKindOfClass:NSString.class] && [url length] ? url : nil;
}

// Every account's lists on this phone, for the GRx account backup: {"accounts": {pk: lists}}.
// shortcut: one upload holds every account (the server caps it at 32 MB); send one per account if that's ever hit.
NSDictionary *IGTFollowData(void) {
    NSMutableDictionary *accounts = [NSMutableDictionary dictionary];
    NSURL *docs = IGTFollowsFileFor(nil).URLByDeletingLastPathComponent;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:docs.path error:nil]) {
        if (![file hasPrefix:@"GRx-follows-"] || ![file hasSuffix:@".json"]) continue;
        NSString *pk = [file substringWithRange:NSMakeRange(12, file.length - 17)];
        NSData *raw = [NSData dataWithContentsOfURL:[docs URLByAppendingPathComponent:file]];
        id lists = raw ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil] : nil;
        if (IGTIsPK(pk) && [lists isKindOfClass:NSDictionary.class]) accounts[pk] = lists;
    }
    return @{ @"accounts": accounts };
}

// Replaces every scan with `data` (a GRx account's copy). Goes through the file so the containers come back mutable.
// Only what IGTCommitScan writes: lists keyed by name, each with string name and dictionary snapshot.
static BOOL IGTValidFollowData(NSDictionary *data) {
    for (id key in data) {
        id entry = data[key];
        if ([key isEqual:@"scans"]) { if (![entry isKindOfClass:NSNumber.class]) return NO; continue; }
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"name"] isKindOfClass:NSString.class]
            || ![entry[@"snapshot"] isKindOfClass:NSDictionary.class]) return NO;
        for (NSString *k in @[@"pics", @"private", @"names", @"verified"]) if (entry[k] && ![entry[k] isKindOfClass:NSDictionary.class]) return NO;
        if (entry[@"owner"] && !IGTIsPK(entry[@"owner"])) return NO;
        if (entry[@"changes"] && ![entry[@"changes"] isKindOfClass:NSArray.class]) return NO;
        for (id change in entry[@"changes"]) { // the dashboard walks these
            if (![change isKindOfClass:NSDictionary.class]) return NO;
            for (NSString *k in @[@"lost", @"gained", @"renamed", @"updated"])
                if (change[k] && ![change[k] isKindOfClass:NSDictionary.class]) return NO;
        }
        if ([entry[@"snapshot"] count] > 2 * kIGTFollowLimit) return NO;
    }
    return YES;
}

// One account's lists into its file: `pk`, else the account the lists name (0.9.51 on), else the signed-in one.
static void IGTWriteFollowData(NSDictionary *data, NSString *pk) {
    if (!IGTValidFollowData(data)) { IGTLog(@"follow data from the account was malformed: ignored"); return; }
    NSString *owner = pk;
    for (id entry in data.allValues) if (!owner && [entry isKindOfClass:NSDictionary.class] && entry[@"owner"]) owner = entry[@"owner"];
    [[NSJSONSerialization dataWithJSONObject:data options:0 error:nil] writeToURL:owner ? IGTFollowsFileFor(owner) : IGTFollowsFile() atomically:YES];
}

// The backup holds every account (0.9.52 on, {"accounts": {pk: lists}}) or one account's lists (before).
void IGTReplaceFollowData(NSDictionary *data) {
    NSDictionary *accounts = data[@"accounts"];
    if ([accounts isKindOfClass:NSDictionary.class]) {
        for (NSString *pk in accounts)
            if (IGTIsPK(pk) && [accounts[pk] isKindOfClass:NSDictionary.class]) IGTWriteFollowData(accounts[pk], pk);
    } else IGTWriteFollowData(data, nil);
    gFollows = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:IGTFollowScanChangedNotification object:nil];
}

NSInteger IGTFollowScanCount(void) { return [IGTFollowsData()[@"scans"] integerValue]; }

// The picture's file name: stable for one picture while the URL's signature and expiry change (as Regram does).
static NSString *IGTPicKey(id url) {
    return [url isKindOfClass:NSString.class] ? [NSURL URLWithString:url].path.lastPathComponent : nil;
}

// What changed on one profile between two scans, for Profile updates. A field the old scan didn't record is skipped.
static NSArray<NSString *> *IGTProfileChanges(NSString *pk, NSDictionary *old, NSDictionary *pics, NSDictionary *privates,
                                              NSDictionary *names, NSDictionary *verified) {
    NSMutableArray *out = [NSMutableArray array];
    if ([old[@"names"] isKindOfClass:NSDictionary.class]) {
        NSString *was = old[@"names"][pk] ?: @"", *now = names[pk] ?: @"";
        if (![was isEqual:now])
            [out addObject:was.length && now.length ? [NSString stringWithFormat:@"Changed name from “%@” to “%@”", was, now]
                         : now.length ? [NSString stringWithFormat:@"Added name “%@”", now]
                                      : [NSString stringWithFormat:@"Removed name “%@”", was]];
    }
    NSString *wasPic = IGTPicKey(old[@"pics"][pk]), *nowPic = IGTPicKey(pics[pk]);
    if (wasPic.length && nowPic.length && ![wasPic isEqual:nowPic]) [out addObject:@"Changed profile picture"];
    if ([old[@"private"] isKindOfClass:NSDictionary.class] && [old[@"private"][pk] boolValue] != [privates[pk] boolValue])
        [out addObject:[privates[pk] boolValue] ? @"Made account private" : @"Made account public"];
    if ([old[@"verified"] isKindOfClass:NSDictionary.class] && [old[@"verified"][pk] boolValue] != [verified[pk] boolValue])
        [out addObject:[verified[pk] boolValue] ? @"Now verified" : @"No longer verified"];
    return out;
}

static void IGTCommitScan(NSString *typeKey, NSString *name, NSDictionary<NSString *, NSString *> *scan, NSDictionary *pics, NSDictionary *privates,
                          NSDictionary *names, NSDictionary *verified, NSString *owner) {
    NSMutableDictionary *data = IGTFollowsData();
    NSMutableDictionary *entry = [data[typeKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    // Only a list of this same account is compared; one saved before 0.9.51 (no owner) may be another account's.
    NSDictionary *previous = [entry[@"owner"] isEqual:owner] ? entry[@"snapshot"] : nil;
    NSString *message = nil;
    if ([previous isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *lost = [NSMutableDictionary dictionary], *gained = [NSMutableDictionary dictionary];
        for (NSString *pk in previous) if (!scan[pk]) lost[pk] = previous[pk];
        NSMutableDictionary *renamed = [NSMutableDictionary dictionary]; // pk → old username
        NSMutableDictionary *updated = [NSMutableDictionary dictionary]; // pk → @[what changed]
        for (NSString *pk in scan) {
            if (!previous[pk]) { gained[pk] = scan[pk]; continue; }
            if (![previous[pk] isEqual:scan[pk]]) renamed[pk] = previous[pk];
            NSArray *what = IGTProfileChanges(pk, entry, pics, privates, names, verified);
            if (what.count) updated[pk] = what;
        }
        if (lost.count || gained.count || renamed.count || updated.count) {
            NSMutableArray *changes = [entry[@"changes"] mutableCopy] ?: [NSMutableArray array];
            [changes insertObject:@{ @"date": IGTNow(), @"lost": lost, @"gained": gained, @"renamed": renamed, @"updated": updated } atIndex:0];
            while (changes.count > 50) [changes removeLastObject];
            entry[@"changes"] = changes;
        }
        if (lost.count && [name isEqualToString:@"Followers"])
            message = [NSString stringWithFormat:@"%lu unfollowed you · see GRx › Profile Analyzer", (unsigned long)lost.count];
    }
    entry[@"snapshot"] = scan;
    entry[@"pics"] = pics;
    entry[@"private"] = privates;
    entry[@"names"] = names;
    entry[@"verified"] = verified;
    entry[@"name"] = name;
    entry[@"owner"] = owner;
    entry[@"date"] = IGTNow();
    for (NSString *key in data.allKeys) // older versions keyed lists by Instagram's list type number
        if (![key isEqualToString:typeKey] && [data[key] isKindOfClass:NSDictionary.class] && [data[key][@"name"] isEqualToString:name])
            [data removeObjectForKey:key];
    data[typeKey] = entry;
    IGTSaveFollows();
    if (message) IGTToast(message);
    IGTLog(@"follow scan saved: %@ (%lu users)", name, (unsigned long)scan.count);
}

NSNumber *IGTTrackedFollower(NSString *pk) {
    NSDictionary *followers = IGTFollowList(@"Followers")[@"snapshot"];
    if (!pk.length || ![followers isKindOfClass:NSDictionary.class]) return nil;
    return @(followers[pk] != nil);
}

#pragma mark - Scanner

// Instagram's paginated user-list loader (verified in 458.0.0).
@interface IGTUserListSource : NSObject
- (instancetype)initWithUserSession:(id)session fetchPath:(NSString *)path endpointLoggingIdentifier:(NSString *)ident;
- (void)setDelegate:(id)delegate;
- (void)fetchData;
- (void)fetchMoreData;
- (NSArray *)allResults;
- (BOOL)moreUsersAvailable;
@end

// Any view controller holding Instagram's IGUserSession (the tab bar controller has one).
id IGTFindUserSession(void) {
    NSMutableArray<UIViewController *> *queue = [NSMutableArray array];
    if (IGTKeyWindow().rootViewController) [queue addObject:IGTKeyWindow().rootViewController];
    for (NSUInteger i = 0; i < queue.count; i++) {
        UIViewController *vc = queue[i];
        id session = IGTIvar(vc, "_userSession");
        if (session) return session;
        [queue addObjectsFromArray:vc.childViewControllers];
        if (vc.presentedViewController) [queue addObject:vc.presentedViewController];
    }
    return nil;
}

@interface IGTFollowScanner : NSObject
@property (nonatomic, strong) IGTUserListSource *source;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *pk; // the account whose list this is
@property (nonatomic) NSUInteger total; // the profile's count for this list, 0 when unknown
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *scan;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *pics; // pk → profile picture URL
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *privates; // pk → YES for private accounts
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *names;    // pk → full name, when set
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *verified; // pk → YES for verified accounts
@property (nonatomic, copy) void (^done)(BOOL ok);
@property (nonatomic) NSUInteger processed; // allResults already read: each page only reads what is new
@property (nonatomic) NSUInteger stamp;     // bumps on every answer, so the watchdog can tell a stall
@end

@implementation IGTFollowScanner
+ (instancetype)scanList:(NSString *)name session:(id)session pk:(NSString *)pk done:(void (^)(BOOL ok))done {
    IGTFollowScanner *s = [self new];
    s.name = name;
    s.pk = pk;
    s.total = [IGTSafeValue(IGTSafeValue(session, @"user"), [name isEqualToString:@"Followers"] ? @"followerCount" : @"followingCount") unsignedIntegerValue];
    s.done = done;
    s.scan = [NSMutableDictionary dictionary];
    s.pics = [NSMutableDictionary dictionary];
    s.privates = [NSMutableDictionary dictionary];
    s.names = [NSMutableDictionary dictionary];
    s.verified = [NSMutableDictionary dictionary];
    NSString *path = [NSString stringWithFormat:@"/friendships/%@/%@/", pk, name.lowercaseString];
    s.source = [[objc_getClass("IGUserListNetworkDataSource") alloc] initWithUserSession:session fetchPath:path
                                                               endpointLoggingIdentifier:@"grx_follow_tracker"];
    [s.source setDelegate:s];
    IGTLog(@"follow scan started: %@", name);
    [s.source fetchData];
    [s watch];
    return s;
}

// Instagram's loader can go silent; without this the scan never ends and blocks every later one until relaunch.
- (void)watch {
    NSUInteger seen = self.stamp;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(90 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.done) return;
        if (self.stamp == seen) [self finish:NO why:@"no answer from Instagram"];
        else [self watch];
    });
}

- (void)finish:(BOOL)ok why:(NSString *)why {
    if (!self.done) return;
    IGTLog(@"follow scan %@: %@ (%lu users)", ok ? @"finished" : @"stopped", why, (unsigned long)self.scan.count);
    if (ok) IGTCommitScan(self.name, self.name, self.scan, self.pics, self.privates, self.names, self.verified, self.pk);
    void (^done)(BOOL) = self.done;
    self.done = nil;
    [self.source setDelegate:nil];
    done(ok);
}

- (void)dataSourceDidFinishLoading:(id)source {
    self.stamp++;
    NSArray *results = [self.source allResults];
    NSUInteger from = MIN(self.processed, results.count);
    self.processed = results.count;
    for (id o in [results subarrayWithRange:NSMakeRange(from, results.count - from)]) {
        id user = IGTSafeValue(o, @"pk") ? o : IGTSafeValue(o, @"user");
        NSString *pk = [IGTSafeValue(user, @"pk") description];
        id username = IGTSafeValue(user, @"username");
        if (pk.length && [username isKindOfClass:NSString.class]) self.scan[pk] = username;
        NSString *pic = IGTProfilePicURL(user);
        if (pk.length && pic.length) self.pics[pk] = pic;
        if (pk.length && [IGTSafeValue(user, @"isPrivate") boolValue]) self.privates[pk] = @YES;
        id fullName = IGTSafeValue(user, @"fullName");
        if (pk.length && [fullName isKindOfClass:NSString.class] && [fullName length]) self.names[pk] = fullName;
        if (pk.length && [IGTSafeValue(user, @"isVerified") boolValue]) self.verified[pk] = @YES;
    }
    if (self.scan.count > kIGTFollowLimit) return [self finish:NO why:@"over the limit"];
    if (![self.source moreUsersAvailable]) return [self finish:YES why:@"complete"];
    [NSNotificationCenter.defaultCenter postNotificationName:IGTFollowScanChangedNotification object:nil]; // progress
    // Slow on purpose: a person scrolling loads a page every few seconds, and so does GRx.
    double delay = 2.5 + arc4random_uniform(2000) / 1000.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.done) [self.source fetchMoreData];
    });
}

- (void)dataSourceDidFailLoad:(id)source { self.stamp++; [self finish:NO why:@"Instagram returned an error"]; }
- (void)dataSourceDidStartLoading:(id)source {}
- (void)dataSourceDidReceiveNetworkResponse:(id)source {}

// Other delegate calls Instagram may make (void, objects only) are ignored instead of crashing.
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [NSMethodSignature signatureWithObjCTypes:"v@:@@@"];
}
- (void)forwardInvocation:(NSInvocation *)inv {}
@end

static IGTFollowScanner *gScanner;

NSString *const IGTFollowScanChangedNotification = @"GRxFollowScanChanged";
BOOL IGTFollowScanRunning(void) { return gScanner != nil; }

// "Followers (1 of 2): 340 of 1,204", or nil when no scan runs.
NSString *IGTFollowScanProgress(void) {
    if (!gScanner) return nil;
    NSString *loaded = [NSNumberFormatter localizedStringFromNumber:@(gScanner.scan.count) numberStyle:NSNumberFormatterDecimalStyle];
    NSString *of = gScanner.total ? [@" of " stringByAppendingString:[NSNumberFormatter localizedStringFromNumber:@(MAX(gScanner.total, gScanner.scan.count))
                                                                                                   numberStyle:NSNumberFormatterDecimalStyle]] : @"";
    return [NSString stringWithFormat:@"%@ (%d of 2): %@%@", gScanner.name, [gScanner.name isEqualToString:@"Followers"] ? 1 : 2, loaded, of];
}
id IGTCurrentUser(void) { return IGTSafeValue(IGTFindUserSession(), @"user"); }

static void IGTFollowScanEnded(void) {
    gScanner = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:IGTFollowScanChangedNotification object:nil];
}

// Kept per Instagram account (stored defaults keys): profile spoofing, when the follower check last ran,
// starred story viewers and the unsent messages log.
static NSArray<NSString *> *IGTPerAccountKeys(void) {
    return @[@"grx.profileSpoof", @"grx.spoofName", @"grx.spoofPosts", @"grx.spoofFollowers", @"grx.spoofFollowing",
             @"grx.spoofVerified", @"grx.followScanDone", @"grx.followScanTried", @"grx.starredViewers", @"grx.unsentMessages"];
}

BOOL IGTIsPerAccountKey(NSString *key) { return [IGTPerAccountKeys() containsObject:[@"grx." stringByAppendingString:key]]; }

// Instagram's signed-in account is `pk` (seen on your profile, after a switch, or from the session). On a change,
// the old account's per-account values are filed under its id and the new one's come back (defaults the first time),
// and the follower lists reload from the new account's file. The first account ever seen keeps what is set.
void IGTNoteAccount(NSString *pk) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *old = [d stringForKey:@"grx.myPK"];
    if (!IGTIsPK(pk) || [pk isEqualToString:old]) return;
    if (old.length) {
        NSMutableDictionary *mine = [NSMutableDictionary dictionary];
        for (NSString *k in IGTPerAccountKeys()) if ([d objectForKey:k]) mine[k] = [d objectForKey:k];
        [d setObject:mine forKey:[@"grx.perAccount." stringByAppendingString:old]];
        NSDictionary *theirs = [d dictionaryForKey:[@"grx.perAccount." stringByAppendingString:pk]];
        for (NSString *k in IGTPerAccountKeys()) theirs[k] ? [d setObject:theirs[k] forKey:k] : [d removeObjectForKey:k];
    }
    [d setObject:pk forKey:@"grx.myPK"];
    IGTLog(@"account: %@ → %@", old.length ? old : @"none", pk);
    [gScanner finish:NO why:@"account switched"];
    gFollows = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:IGTSettingsChangedNotification object:@"profileSpoof"];
    [NSNotificationCenter.defaultCenter postNotificationName:IGTFollowScanChangedNotification object:nil];
}

// Followers, then Following. `manual` ("Scan") runs even with tracking off, skips the once-a-day check and reports the result.
void IGTRunFollowScan(BOOL manual) {
    if (gScanner) return;
    id session = IGTFindUserSession();
    IGTNoteAccount([IGTSafeValue(session, @"pk") description]); // the dates below and the saved lists are this account's
    if ((!manual && !IGTFlag(@"followTracker")) || !objc_getClass("IGUserListNetworkDataSource")) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSDate *last = [d objectForKey:@"grx.followScanDone"], *tried = [d objectForKey:@"grx.followScanTried"];
    if (!manual && ((last && -last.timeIntervalSinceNow < 24 * 3600) || (tried && -tried.timeIntervalSinceNow < 3600))) return;
    NSString *pk = [d stringForKey:@"grx.myPK"];
    if (!session || !pk.length) { if (manual) IGTToast(@"Open your profile once, then try again"); return; }
    id me = IGTSafeValue(session, @"user");
    for (NSString *key in @[@"followerCount", @"followingCount"]) {
        if ([IGTSafeValue(me, key) unsignedIntegerValue] > kIGTFollowLimit) {
            IGTLog(@"follow scan skipped: %@ over %lu", key, (unsigned long)kIGTFollowLimit);
            if (manual) IGTToast([NSString stringWithFormat:@"Too many followers to track (limit %lu)", (unsigned long)kIGTFollowLimit]);
            return;
        }
    }
    [d setObject:NSDate.date forKey:@"grx.followScanTried"];
    if (manual) IGTToast(@"Checking followers in the background…");
    gScanner = [IGTFollowScanner scanList:@"Followers" session:session pk:pk done:^(BOOL ok) {
        if (!ok) { IGTFollowScanEnded(); if (manual) IGTToast(@"Follower check stopped. Try again later."); return; }
        gScanner = [IGTFollowScanner scanList:@"Following" session:session pk:pk done:^(BOOL ok2) {
            if (ok2) {
                [d setObject:NSDate.date forKey:@"grx.followScanDone"];
                IGTFollowsData()[@"scans"] = @(IGTFollowScanCount() + 1);
                IGTSaveFollows();
                IGTAccountSaveFollows();
            }
            IGTFollowScanEnded();
            if (manual) IGTToast(ok2 ? @"Follower check done" : @"Follower check stopped. Try again later.");
        }];
    }];
    [NSNotificationCenter.defaultCenter postNotificationName:IGTFollowScanChangedNotification object:nil];
}

// Instagram tells its tab bar when you switch accounts (460).
%group AccountSwitch
%hook IGTabBarController
- (void)didSwitchToAccountWithUserPk:(id)pk {
    %orig;
    IGTNoteAccount([pk description]);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGTabBarController"), @selector(didSwitchToAccountWithUserPk:), @"per-account data"))
        %init(AccountSwitch);
    // First check about half a minute after Instagram opens or comes back, once a day.
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ IGTRunFollowScan(NO); });
    }];
}
