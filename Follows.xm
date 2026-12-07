// Unfollower tracker. Passive: IGG only records the users Instagram already shows you while you scroll
// your own Followers or Following list to the end; it makes no requests of its own. Each complete scan
// is compared with the previous one. Data stays on the device in Documents/IGG-follows.json.
#import "IGT.h"

@interface IGFollowListViewController : UIViewController
- (NSInteger)followListType;
@end

static char kScanKey, kScanDoneKey;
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
    NSString *message;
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
        message = [name isEqualToString:@"Followers"]
            ? [NSString stringWithFormat:@"%lu unfollowed you · %lu new followers", (unsigned long)lost.count, (unsigned long)gained.count]
            : [NSString stringWithFormat:@"Following: %lu removed · %lu added", (unsigned long)lost.count, (unsigned long)gained.count];
    } else {
        message = [NSString stringWithFormat:@"Saved %lu %@. Scan again later to see changes.", (unsigned long)scan.count, name.lowercaseString];
    }
    entry[@"snapshot"] = scan;
    entry[@"name"] = name;
    entry[@"date"] = IGTNow();
    data[typeKey] = entry;
    IGTSaveFollows();
    IGTToast(message);
    IGTLog(@"follow scan saved: %@ (%lu users)", name, (unsigned long)scan.count);
}

static void IGTTrackFollowList(IGFollowListViewController *vc, NSArray *objects) {
    NSString *myPK = [NSUserDefaults.standardUserDefaults stringForKey:@"igg.myPK"];
    id contextPK = IGTIvar(vc, "_contextPK");
    if (!myPK || ![[contextPK description] isEqualToString:myPK]) return; // only your own lists
    if (![vc respondsToSelector:@selector(followListType)] || objc_getAssociatedObject(vc, &kScanDoneKey)) return;

    NSMutableDictionary *scan = objc_getAssociatedObject(vc, &kScanKey);
    if (!scan) {
        scan = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(vc, &kScanKey, scan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSUInteger followsMe = 0;
    for (id o in objects) {
        id user = IGTSafeValue(o, @"pk") ? o : IGTSafeValue(o, @"user");
        NSString *pk = [IGTSafeValue(user, @"pk") description];
        id username = IGTSafeValue(user, @"username");
        if (!pk.length || ![username isKindOfClass:NSString.class]) continue;
        scan[pk] = username;
        if ([IGTSafeValue(user, @"followsCurrentUser") boolValue]) followsMe++;
    }
    if (!IGTBoolIvar(vc, "_reachedUserListEnd") || !scan.count) return;

    // Which list is this? Prefer matching the profile counts; fall back to "do they follow me".
    NSInteger followers = [IGTIvar(vc, "_followerUserCount") integerValue];
    NSInteger following = [IGTIvar(vc, "_followingUserCount") integerValue];
    NSInteger n = scan.count;
    BOOL isFollowers = (followers > 0 && following > 0 && labs(followers - following) > MAX(followers, following) / 30)
        ? labs(n - followers) <= labs(n - following)
        : followsMe > n * 0.8;
    NSInteger expected = isFollowers ? followers : following;
    if (expected > 0 && n < expected * 0.97) { // filtered by search, or not fully loaded: don't save a partial list
        IGTLog(@"follow scan incomplete: %ld of %ld", (long)n, (long)expected);
        return;
    }
    objc_setAssociatedObject(vc, &kScanDoneKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IGTCommitScan([@([vc followListType]) stringValue], isFollowers ? @"Followers" : @"Following", scan);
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
        return e ? [NSString stringWithFormat:@"%@: %lu, last scan %@", label, (unsigned long)[e[@"snapshot"] count],
                    [e[@"date"] substringToIndex:MIN((NSUInteger)10, [e[@"date"] length])]]
                 : [NSString stringWithFormat:@"%@: not scanned yet", label];
    };
    self.sections = @[
        @{ @"title": @"Unfollowed you", @"rows": unfollowed,
           @"footer": @"Open your Followers list and scroll to the bottom to scan. Each scan is compared with the last one." },
        @{ @"title": @"New followers", @"rows": newFollowers },
        @{ @"title": @"Don't follow you back", @"rows": notBack,
           @"footer": [NSString stringWithFormat:@"%@\n%@\nScan your Following list too for this section.",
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

%group FollowTracker
%hook IGFollowListViewController
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (IGTFlag(@"followTracker") && [objects isKindOfClass:NSArray.class]) IGTTrackFollowList(self, objects);
    return objects;
}
%end
%end

%ctor {
    if (IGTCanHook(objc_getClass("IGFollowListViewController"), @selector(objectsForListAdapter:), @"unfollower tracker"))
        %init(FollowTracker);
}
