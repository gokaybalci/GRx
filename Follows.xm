// Unfollower tracker. Once a day, while Instagram is open, IGG loads your own Followers and Following
// lists through Instagram's own list loader (your normal login, one page every few seconds), and
// compares each complete list with the previous one. Lists over kIGTFollowLimit are skipped: loading
// them would take too long and trip Instagram's rate limits. Data stays in Documents/IGG-follows.json.
#import "IGT.h"

static const NSUInteger kIGTFollowLimit = 10000;
static NSMutableDictionary *gFollows; // main thread only

static NSURL *IGTFollowsFile(void) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [docs URLByAppendingPathComponent:@"IGG-follows.json"];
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
    [NSFileManager.defaultManager removeItemAtURL:IGTFollowsFile() error:nil];
}

static NSString *IGTNow(void) {
    NSISO8601DateFormatter *f = [NSISO8601DateFormatter new];
    return [f stringFromDate:NSDate.date];
}

// Entry for "Followers" or "Following", whichever list type it was recorded under.
static NSDictionary *IGTFollowEntry(NSString *name) {
    for (NSDictionary *entry in IGTFollowsData().allValues)
        if ([entry isKindOfClass:NSDictionary.class] && [entry[@"name"] isEqualToString:name]) return entry;
    return nil;
}

static void IGTCommitScan(NSString *typeKey, NSString *name, NSDictionary<NSString *, NSString *> *scan) {
    NSMutableDictionary *data = IGTFollowsData();
    NSMutableDictionary *entry = [data[typeKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSDictionary *previous = entry[@"snapshot"];
    NSString *message = nil;
    if ([previous isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *lost = [NSMutableDictionary dictionary], *gained = [NSMutableDictionary dictionary];
        for (NSString *pk in previous) if (!scan[pk]) lost[pk] = previous[pk];
        for (NSString *pk in scan) if (!previous[pk]) gained[pk] = scan[pk];
        if (lost.count || gained.count) {
            NSMutableArray *changes = [entry[@"changes"] mutableCopy] ?: [NSMutableArray array];
            [changes insertObject:@{ @"date": IGTNow(), @"lost": lost, @"gained": gained } atIndex:0];
            while (changes.count > 50) [changes removeLastObject];
            entry[@"changes"] = changes;
        }
        if (lost.count && [name isEqualToString:@"Followers"])
            message = [NSString stringWithFormat:@"%lu unfollowed you · see IGG settings › Followers", (unsigned long)lost.count];
    }
    entry[@"snapshot"] = scan;
    entry[@"name"] = name;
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
    NSDictionary *followers = IGTFollowEntry(@"Followers")[@"snapshot"];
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
static id IGTFindUserSession(void) {
    NSMutableArray<UIViewController *> *queue = [NSMutableArray array];
    if (IGTKeyWindow().rootViewController) [queue addObject:IGTKeyWindow().rootViewController];
    while (queue.count) {
        UIViewController *vc = queue.firstObject;
        [queue removeObjectAtIndex:0];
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
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *scan;
@property (nonatomic, copy) void (^done)(BOOL ok);
@end

@implementation IGTFollowScanner
+ (instancetype)scanList:(NSString *)name session:(id)session pk:(NSString *)pk done:(void (^)(BOOL ok))done {
    IGTFollowScanner *s = [self new];
    s.name = name;
    s.done = done;
    s.scan = [NSMutableDictionary dictionary];
    NSString *path = [NSString stringWithFormat:@"/friendships/%@/%@/", pk, name.lowercaseString];
    s.source = [[objc_getClass("IGUserListNetworkDataSource") alloc] initWithUserSession:session fetchPath:path
                                                               endpointLoggingIdentifier:@"igg_follow_tracker"];
    [s.source setDelegate:s];
    IGTLog(@"follow scan started: %@", name);
    [s.source fetchData];
    return s;
}

- (void)finish:(BOOL)ok why:(NSString *)why {
    if (!self.done) return;
    IGTLog(@"follow scan %@: %@ (%lu users)", ok ? @"finished" : @"stopped", why, (unsigned long)self.scan.count);
    if (ok) IGTCommitScan(self.name, self.name, self.scan);
    void (^done)(BOOL) = self.done;
    self.done = nil;
    [self.source setDelegate:nil];
    done(ok);
}

- (void)dataSourceDidFinishLoading:(id)source {
    for (id o in [self.source allResults]) {
        id user = IGTSafeValue(o, @"pk") ? o : IGTSafeValue(o, @"user");
        NSString *pk = [IGTSafeValue(user, @"pk") description];
        id username = IGTSafeValue(user, @"username");
        if (pk.length && [username isKindOfClass:NSString.class]) self.scan[pk] = username;
    }
    if (self.scan.count > kIGTFollowLimit) return [self finish:NO why:@"over the limit"];
    if (![self.source moreUsersAvailable]) return [self finish:YES why:@"complete"];
    // Slow on purpose: a person scrolling loads a page every few seconds, and so does IGG.
    double delay = 2.5 + arc4random_uniform(2000) / 1000.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.done) [self.source fetchMoreData];
    });
}

- (void)dataSourceDidFailLoad:(id)source { [self finish:NO why:@"Instagram returned an error"]; }
- (void)dataSourceDidStartLoading:(id)source {}
- (void)dataSourceDidReceiveNetworkResponse:(id)source {}

// Other delegate calls Instagram may make (void, objects only) are ignored instead of crashing.
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [NSMethodSignature signatureWithObjCTypes:"v@:@@@"];
}
- (void)forwardInvocation:(NSInvocation *)inv {}
@end

static IGTFollowScanner *gScanner;

// Followers, then Following. `manual` skips the once-a-day check and reports the result.
void IGTRunFollowScan(BOOL manual) {
    if (gScanner || !IGTFlag(@"followTracker") || !objc_getClass("IGUserListNetworkDataSource")) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSDate *last = [d objectForKey:@"igg.followScanDone"], *tried = [d objectForKey:@"igg.followScanTried"];
    if (!manual && ((last && -last.timeIntervalSinceNow < 24 * 3600) || (tried && -tried.timeIntervalSinceNow < 3600))) return;
    id session = IGTFindUserSession();
    NSString *pk = [IGTSafeValue(session, @"pk") description] ?: [d stringForKey:@"igg.myPK"];
    if (!session || !pk.length) { if (manual) IGTToast(@"Open your profile once, then try again"); return; }
    id me = IGTSafeValue(session, @"user");
    for (NSString *key in @[@"followerCount", @"followingCount"]) {
        if ([IGTSafeValue(me, key) unsignedIntegerValue] > kIGTFollowLimit) {
            IGTLog(@"follow scan skipped: %@ over %lu", key, (unsigned long)kIGTFollowLimit);
            if (manual) IGTToast([NSString stringWithFormat:@"Too many followers to track (limit %lu)", (unsigned long)kIGTFollowLimit]);
            return;
        }
    }
    [d setObject:NSDate.date forKey:@"igg.followScanTried"];
    if (manual) IGTToast(@"Checking followers in the background…");
    gScanner = [IGTFollowScanner scanList:@"Followers" session:session pk:pk done:^(BOOL ok) {
        if (!ok) { gScanner = nil; if (manual) IGTToast(@"Follower check stopped. Try again later."); return; }
        gScanner = [IGTFollowScanner scanList:@"Following" session:session pk:pk done:^(BOOL ok2) {
            gScanner = nil;
            if (ok2) [d setObject:NSDate.date forKey:@"igg.followScanDone"];
            if (manual) IGTToast(ok2 ? @"Follower check done" : @"Follower check stopped. Try again later.");
        }];
    }];
}

#pragma mark - Report screen

@interface IGTFollowReportController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *sections; // title, footer, rows: [@[username, detail]]
@end

@implementation IGTFollowReportController
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Followers";
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSDictionary *followers = IGTFollowEntry(@"Followers"), *following = IGTFollowEntry(@"Following");
    NSMutableArray *unfollowed = [NSMutableArray array], *newFollowers = [NSMutableArray array];
    for (NSDictionary *change in followers[@"changes"]) {
        NSString *day = [change[@"date"] substringToIndex:MIN((NSUInteger)10, [change[@"date"] length])];
        for (NSString *pk in change[@"lost"]) [unfollowed addObject:@[change[@"lost"][pk], day]];
        for (NSString *pk in change[@"gained"]) [newFollowers addObject:@[change[@"gained"][pk], day]];
    }
    NSMutableArray *notBack = [NSMutableArray array];
    NSDictionary *followerSet = followers[@"snapshot"];
    for (NSString *pk in following[@"snapshot"])
        if (followerSet && !followerSet[pk]) [notBack addObject:@[following[@"snapshot"][pk], @""]];
    [notBack sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];

    NSString *(^when)(NSDictionary *, NSString *) = ^NSString *(NSDictionary *e, NSString *label) {
        return e ? [NSString stringWithFormat:@"%@: %lu, last check %@", label, (unsigned long)[e[@"snapshot"] count],
                    [e[@"date"] substringToIndex:MIN((NSUInteger)10, [e[@"date"] length])]]
                 : [NSString stringWithFormat:@"%@: not checked yet", label];
    };
    self.sections = @[
        @{ @"title": @"Unfollowed you", @"rows": unfollowed,
           @"footer": @"IGG checks once a day while Instagram is open, and compares with the last check." },
        @{ @"title": @"New followers", @"rows": newFollowers },
        @{ @"title": @"Don't follow you back", @"rows": notBack,
           @"footer": [NSString stringWithFormat:@"%@\n%@",
                       when(followers, @"Followers"), when(following, @"Following")] },
    ];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return MAX([self.sections[s][@"rows"] count], 1); }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return self.sections[s][@"title"]; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s { return self.sections[s][@"footer"]; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSArray *rows = self.sections[ip.section][@"rows"];
    if (!rows.count) {
        cell.textLabel.text = @"None";
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    cell.textLabel.text = [@"@" stringByAppendingString:rows[ip.row][0]];
    cell.detailTextLabel.text = rows[ip.row][1];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSArray *rows = self.sections[ip.section][@"rows"];
    if (!rows.count) return;
    NSURLComponents *url = [NSURLComponents componentsWithString:@"instagram://user"];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"username" value:rows[ip.row][0]]];
    [self.presentingViewController dismissViewControllerAnimated:YES completion:^{
        [UIApplication.sharedApplication openURL:url.URL options:@{} completionHandler:nil];
    }];
}
@end

void IGTShowFollowReport(UINavigationController *nav) {
    [nav pushViewController:[IGTFollowReportController new] animated:YES];
}

%ctor {
    if (IGTIsExtension()) return;
    // First check about half a minute after Instagram opens or comes back, once a day.
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ IGTRunFollowScan(NO); });
    }];
}
