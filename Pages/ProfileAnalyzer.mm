// Profile Analyzer: a dashboard over the follower scans in Follows.xm (who doesn't follow back, mutuals,
// what changed between scans). The main-menu row opens it directly; this page only carries its settings
// so they get defaults and show up in search.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTProfileAnalyzerPage(void) {
    return @[
        @{ @"footer": @"GRx checks your followers once a day while Instagram is open, slowly, like scrolling the list. Accounts over 10,000 followers can't be tracked. Each Instagram account on this phone is tracked on its own. Scans stay on this phone unless you log in to a GRx account (Settings › Account), which backs them up.",
           @"items": @[
            @{ @"key": @"followTracker", @"title": @"Track Unfollowers", @"default": @YES },
            @{ @"title": @"Reset Follower Data", @"action": [^(UINavigationController *nav) {
                IGTConfirm(@"Delete all saved follower scans?", @"Delete", ^{ IGTResetFollowData(); IGTToast(@"Follower data deleted"); });
            } copy] },
        ] },
    ];
}

#pragma mark - Look

#define kPABackground IGTPalette(IGTPaletteBackground)
#define kPACard IGTPalette(IGTPaletteCard)
#define kPADim IGTPalette(IGTPaletteDim)
#define kPALine IGTPalette(IGTPaletteLine)

static UILabel *IGTPALabel(NSString *text, UIFont *font, UIColor *color) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = font;
    l.textColor = color;
    return l;
}

static UIFont *IGTPARounded(CGFloat size, UIFontWeight weight) {
    UIFont *f = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return d ? [UIFont fontWithDescriptor:d size:size] : f;
}

static UIBarButtonItem *IGTPACircleButton(UIButton *b, NSString *symbol) {
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17
        weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    b.tintColor = IGTPalette(IGTPaletteText);
    b.backgroundColor = kPACard;
    b.layer.cornerRadius = 20;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [IGTPalette(IGTPaletteText) colorWithAlphaComponent:0.12].CGColor;
    [b.widthAnchor constraintEqualToConstant:40].active = YES;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    return [[UIBarButtonItem alloc] initWithCustomView:b];
}

static void IGTPAOnTap(UIView *view, void (^tap)(void)) {
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(id sender) { tap(); };
    objc_setAssociatedObject(view, (__bridge void *)target, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.userInteractionEnabled = YES;
    [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)]];
}

// "Yesterday, 22:51" for an ISO date from Follows.xm.
static NSString *IGTPAWhen(NSString *iso) {
    NSDate *date = iso ? [[NSISO8601DateFormatter new] dateFromString:iso] : nil;
    if (!date) return @"";
    NSDateFormatter *day = [NSDateFormatter new], *time = [NSDateFormatter new];
    day.dateStyle = NSDateFormatterMediumStyle;
    day.doesRelativeDateFormatting = YES;
    time.dateFormat = @"HH:mm";
    return [NSString stringWithFormat:@"%@, %@", [day stringFromDate:date], [time stringFromDate:date]];
}

// Round avatar at `size` points; `done` runs on the main thread, right away when cached.
// shortcut: Instagram's picture URLs expire after some days, so old scans show gray circles until the next scan.
static void IGTPAAvatar(NSString *url, CGFloat size, void (^done)(UIImage *image)) {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    NSString *key = [NSString stringWithFormat:@"%@#%g", url, size];
    UIImage *hit = [cache objectForKey:key];
    if (hit) { done(hit); return; }
    NSURL *u = url.length ? [NSURL URLWithString:url] : nil;
    if (!u) return;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (!image) return;
        UIImage *round = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, size, size)] addClip];
            [image drawInRect:CGRectMake(0, 0, size, size)];
        }];
        dispatch_async(dispatch_get_main_queue(), ^{ [cache setObject:round forKey:key]; done(round); });
    }] resume];
}

static UIImageView *IGTPAAvatarView(NSString *url, CGFloat size) {
    UIImageView *iv = [UIImageView new];
    iv.backgroundColor = kPALine;
    iv.layer.cornerRadius = size / 2;
    iv.clipsToBounds = YES;
    [iv.widthAnchor constraintEqualToConstant:size].active = YES;
    [iv.heightAnchor constraintEqualToConstant:size].active = YES;
    __weak UIImageView *weak = iv;
    IGTPAAvatar(url, size * UIScreen.mainScreen.scale, ^(UIImage *image) { weak.image = image; });
    return iv;
}

static UIImage *IGTPAPlaceholder(CGFloat size) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [kPALine setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, size, size)] fill];
    }];
}

static void IGTPAOpenProfile(UINavigationController *nav, NSString *username) {
    NSURLComponents *url = [NSURLComponents componentsWithString:@"instagram://user"];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"username" value:username]];
    [nav dismissViewControllerAnimated:YES completion:^{
        [UIApplication.sharedApplication openURL:url.URL options:@{} completionHandler:nil];
    }];
}

#pragma mark - User list

// Rows are @[username, detail, picture URL] plus @(private) when the scan knows; a section is @{title, rows}.
@interface IGTPAListController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *sections;    // shown
@property (nonatomic, copy) NSArray<NSDictionary *> *allSections; // before the Public/Private filter
@end

@implementation IGTPAListController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = kPABackground;
    self.tableView.separatorColor = kPALine;
    self.navigationItem.hidesBackButton = YES;
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    [back addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.leftBarButtonItem = IGTPACircleButton(back, @"chevron.left");
    self.allSections = self.sections;
    BOOL knowsPrivacy = NO;
    for (NSDictionary *s in self.allSections) for (NSArray *row in s[@"rows"]) if (row.count > 3) knowsPrivacy = YES;
    if (!knowsPrivacy) return; // lists from older scans, or activity lists
    UISegmentedControl *filter = [[UISegmentedControl alloc] initWithItems:@[@"All", @"Public", @"Private"]];
    filter.selectedSegmentIndex = 0;
    filter.selectedSegmentTintColor = kPACard;
    [filter setTitleTextAttributes:@{ NSForegroundColorAttributeName: IGTPalette(IGTPaletteText) } forState:UIControlStateNormal];
    [filter addTarget:self action:@selector(filterChanged:) forControlEvents:UIControlEventValueChanged];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 52)];
    filter.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:filter];
    [NSLayoutConstraint activateConstraints:@[
        [filter.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [filter.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20],
        [filter.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
    ]];
    self.tableView.tableHeaderView = header;
}
- (void)back { [self.navigationController popViewControllerAnimated:YES]; }
- (void)filterChanged:(UISegmentedControl *)filter {
    NSInteger want = filter.selectedSegmentIndex; // 0 all, 1 public, 2 private
    NSMutableArray *sections = [NSMutableArray array];
    for (NSDictionary *s in self.allSections) {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSArray *row in s[@"rows"]) {
            BOOL isPrivate = row.count > 3 && [row[3] boolValue];
            if (want == 0 || (want == 2) == isPrivate) [rows addObject:row];
        }
        [sections addObject:@{ @"title": s[@"title"] ?: @"", @"rows": rows }];
    }
    self.sections = sections;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return MAX([self.sections[s][@"rows"] count], 1); }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return self.sections.count > 1 ? [NSString stringWithFormat:@"%@ (%lu)", self.sections[s][@"title"], (unsigned long)[self.sections[s][@"rows"] count]] : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = kPACard;
    cell.textLabel.textColor = IGTPalette(IGTPaletteText);
    cell.detailTextLabel.textColor = kPADim;
    NSArray *rows = self.sections[ip.section][@"rows"];
    if (!rows.count) {
        cell.textLabel.text = @"None yet";
        cell.textLabel.textColor = kPADim;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSArray *row = rows[ip.row];
    cell.textLabel.text = [@"@" stringByAppendingString:row[0]];
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    NSString *detail = row.count > 3 && [row[3] boolValue] ? ([row[1] length] ? [row[1] stringByAppendingString:@" · Private"] : @"Private") : row[1];
    cell.detailTextLabel.text = detail.length ? detail : nil;
    cell.imageView.image = IGTPAPlaceholder(44);
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    __weak UITableViewCell *weak = cell;
    IGTPAAvatar(row[2], 44, ^(UIImage *image) { weak.imageView.image = image; });
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSArray *rows = self.sections[ip.section][@"rows"];
    if (rows.count) IGTPAOpenProfile(self.navigationController, rows[ip.row][0]);
}
@end

static void IGTPAShowList(UINavigationController *nav, NSString *title, NSArray<NSDictionary *> *sections) {
    IGTPAListController *vc = [[IGTPAListController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    vc.title = title;
    vc.sections = sections;
    [nav pushViewController:vc animated:YES];
}

#pragma mark - Ring

@interface IGTPARing : UIView
@property (nonatomic) double fraction; // < 0: no data
@property (nonatomic, strong) CAShapeLayer *track, *bar;
@end

@implementation IGTPARing
+ (instancetype)ringWithFraction:(double)fraction {
    IGTPARing *r = [self new];
    r.fraction = fraction;
    r.track = [CAShapeLayer layer];
    r.bar = [CAShapeLayer layer];
    for (CAShapeLayer *l in @[r.track, r.bar]) {
        l.fillColor = UIColor.clearColor.CGColor;
        l.lineWidth = 6;
        l.lineCap = kCALineCapRound;
        [r.layer addSublayer:l];
    }
    r.track.strokeColor = kPALine.CGColor;
    r.bar.strokeColor = IGTPalette(IGTPaletteText).CGColor;
    r.bar.strokeEnd = MAX(fraction, 0);
    UILabel *label = IGTPALabel(fraction < 0 ? @"–" : [NSString stringWithFormat:@"%ld%%", lround(fraction * 100)],
                                IGTPARounded(15, UIFontWeightSemibold), IGTPalette(IGTPaletteText));
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [r addSubview:label];
    [label.centerXAnchor constraintEqualToAnchor:r.centerXAnchor].active = YES;
    [label.centerYAnchor constraintEqualToAnchor:r.centerYAnchor].active = YES;
    [r.widthAnchor constraintEqualToConstant:72].active = YES;
    [r.heightAnchor constraintEqualToConstant:72].active = YES;
    return r;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius = MIN(self.bounds.size.width, self.bounds.size.height) / 2 - 3;
    CGPoint c = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:c radius:radius startAngle:-M_PI_2 endAngle:M_PI_2 * 3 clockwise:YES];
    self.track.path = p.CGPath;
    self.bar.path = p.CGPath;
}
@end

#pragma mark - Dashboard

@interface IGTPAController : UIViewController
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIButton *more;
@property (nonatomic, strong) id observer;
@end

@implementation IGTPAController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Profile Analyzer";
    self.view.backgroundColor = kPABackground;
    self.navigationItem.hidesBackButton = YES;
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    [back addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.leftBarButtonItem = IGTPACircleButton(back, @"chevron.left");
    self.more = [UIButton buttonWithType:UIButtonTypeSystem];
    self.more.showsMenuAsPrimaryAction = YES;
    self.navigationItem.rightBarButtonItem = IGTPACircleButton(self.more, @"ellipsis");

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];
    self.stack = [UIStackView new];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 16;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:self.stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [self.stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],
        [self.stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:16],
        [self.stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-16],
    ]];
    __weak IGTPAController *weak = self;
    self.observer = [NSNotificationCenter.defaultCenter addObserverForName:IGTFollowScanChangedNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [weak reload]; }];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self.observer]; }
- (void)back { [self.navigationController popViewControllerAnimated:YES]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }

- (void)reload {
    __weak IGTPAController *weak = self;
    UIAction *track = [UIAction actionWithTitle:@"Track Unfollowers" image:[UIImage systemImageNamed:@"clock.arrow.circlepath"]
                                     identifier:nil handler:^(UIAction *a) { IGTSet(@"followTracker", @(!IGTFlag(@"followTracker"))); [weak reload]; }];
    track.state = IGTFlag(@"followTracker") ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *reset = [UIAction actionWithTitle:@"Reset Follower Data" image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                        handler:^(UIAction *a) {
        IGTConfirm(@"Delete all saved follower scans?", @"Delete", ^{ IGTResetFollowData(); IGTToast(@"Follower data deleted"); [weak reload]; });
    }];
    reset.attributes = UIMenuElementAttributesDestructive;
    self.more.menu = [UIMenu menuWithTitle:@"Track Unfollowers checks once a day while Instagram is open" children:@[track, reset]];

    for (UIView *v in self.stack.arrangedSubviews) [v removeFromSuperview];
    [self build];
}

// Everything on screen comes from the last scan of each list and the changes between scans.
- (void)build {
    NSDictionary *followersList = IGTFollowList(@"Followers"), *followingList = IGTFollowList(@"Following");
    NSDictionary *followers = followersList[@"snapshot"], *following = followingList[@"snapshot"];
    NSMutableDictionary *pics = [NSMutableDictionary dictionary];
    [pics addEntriesFromDictionary:followersList[@"pics"]];
    [pics addEntriesFromDictionary:followingList[@"pics"]];
    NSMutableDictionary *privates = [NSMutableDictionary dictionary];
    if ([followersList[@"private"] isKindOfClass:NSDictionary.class]) [privates addEntriesFromDictionary:followersList[@"private"]];
    if ([followingList[@"private"] isKindOfClass:NSDictionary.class]) [privates addEntriesFromDictionary:followingList[@"private"]];
    BOOL knowsPrivacy = followersList[@"private"] != nil && followingList[@"private"] != nil; // scans before this build didn't save it
    BOOL scanned = followers && following;

    NSArray *(^rowsFor)(NSDictionary *, NSArray *, NSString *) = ^NSArray *(NSDictionary *names, NSArray *pks, NSString *detail) {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *pk in pks)
            [rows addObject:knowsPrivacy ? @[names[pk], detail ?: @"", pics[pk] ?: @"", @([privates[pk] boolValue])]
                                         : @[names[pk], detail ?: @"", pics[pk] ?: @""]];
        [rows sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] caseInsensitiveCompare:b[0]]; }];
        return rows;
    };
    NSMutableArray *notBack = [NSMutableArray array], *youDont = [NSMutableArray array], *mutual = [NSMutableArray array];
    for (NSString *pk in following) [(followers[pk] ? mutual : notBack) addObject:pk];
    for (NSString *pk in followers) if (!following[pk]) [youDont addObject:pk];
    NSUInteger everyone = followers.count + following.count - mutual.count;

    // Activity: every change both lists recorded, newest first.
    NSMutableArray *gained = [NSMutableArray array], *lost = [NSMutableArray array], *followed = [NSMutableArray array],
                   *unfollowed = [NSMutableArray array], *boomerangs = [NSMutableArray array], *updates = [NSMutableArray array];
    NSMutableSet *seenRenames = [NSMutableSet set];
    for (NSDictionary *list in @[followersList ?: @{}, followingList ?: @{}]) {
        BOOL isFollowers = list == followersList;
        NSArray *changes = list[@"changes"];
        for (NSUInteger i = 0; i < changes.count; i++) {
            NSDictionary *change = changes[i];
            NSString *when = IGTPAWhen(change[@"date"]);
            for (NSString *pk in change[@"gained"]) {
                NSArray *row = @[change[@"gained"][pk], when, pics[pk] ?: @""];
                [(isFollowers ? gained : followed) addObject:row];
                if (!isFollowers) continue;
                for (NSUInteger j = i + 1; j < changes.count; j++) // unfollowed you earlier, then followed again
                    if (changes[j][@"lost"][pk]) { [boomerangs addObject:row]; break; }
            }
            for (NSString *pk in change[@"lost"]) [(isFollowers ? lost : unfollowed) addObject:@[change[@"lost"][pk], when, pics[pk] ?: @""]];
            for (NSString *pk in change[@"renamed"]) {
                NSString *now = followers[pk] ?: following[pk] ?: change[@"renamed"][pk];
                NSString *seen = [NSString stringWithFormat:@"%@ %@", pk, change[@"renamed"][pk]]; // mutuals show up in both lists
                if ([seenRenames containsObject:seen]) continue;
                [seenRenames addObject:seen];
                [updates addObject:@[now, [NSString stringWithFormat:@"was @%@ · %@", change[@"renamed"][pk], when], pics[pk] ?: @""]];
            }
            NSDictionary *updated = [change[@"updated"] isKindOfClass:NSDictionary.class] ? change[@"updated"] : nil;
            for (NSString *pk in updated) {
                NSString *now = followers[pk] ?: following[pk];
                if (!now || ![updated[pk] isKindOfClass:NSArray.class]) continue;
                for (NSString *what in updated[pk]) {
                    if (![what isKindOfClass:NSString.class]) continue;
                    // Mutuals show up in both lists' scans, minutes apart: one row per change per day.
                    NSString *day = [change[@"date"] isKindOfClass:NSString.class] && [change[@"date"] length] >= 10 ? [change[@"date"] substringToIndex:10] : when;
                    NSString *seen = [NSString stringWithFormat:@"%@ %@ %@", pk, what, day];
                    if ([seenRenames containsObject:seen]) continue;
                    [seenRenames addObject:seen];
                    [updates addObject:@[now, [NSString stringWithFormat:@"%@ · %@", what, when], pics[pk] ?: @""]];
                }
            }
        }
    }

    [self addHeaderWithScanned:scanned followers:followers.count following:following.count];
    [self addScanButtonWithDate:followingList[@"date"]];

    [self.stack addArrangedSubview:[self title:@"Relationships" action:nil]];
    NSArray *cards = @[
        [self cardTitle:@"Not following you back" rows:rowsFor(following, notBack, nil) of:everyone scanned:scanned],
        [self cardTitle:@"You don't follow back" rows:rowsFor(followers, youDont, nil) of:everyone scanned:scanned],
        [self cardTitle:@"Mutual followers" rows:rowsFor(following, mutual, nil) of:everyone scanned:scanned],
    ];
    for (NSUInteger i = 0; i < cards.count; i += 2) {
        UIStackView *pair = [[UIStackView alloc] initWithArrangedSubviews:[cards subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)2, cards.count - i))]];
        pair.spacing = 12;
        pair.distribution = UIStackViewDistributionFillEqually;
        [self.stack addArrangedSubview:pair];
    }

    NSArray<NSDictionary *> *activity = @[
        @{ @"title": @"Followers gained", @"rows": gained }, @{ @"title": @"Followers lost", @"rows": lost },
        @{ @"title": @"You followed", @"rows": followed }, @{ @"title": @"You unfollowed", @"rows": unfollowed },
        @{ @"title": @"Boomerangs", @"rows": boomerangs }, @{ @"title": @"Profile updates", @"rows": updates },
    ];
    __weak IGTPAController *weak = self;
    UIView *activityTitle = [self title:@"Activity" action:^{ IGTPAShowList(weak.navigationController, @"Activity", activity); }];
    [self.stack setCustomSpacing:24 afterView:self.stack.arrangedSubviews.lastObject];
    [self.stack addArrangedSubview:activityTitle];
    [self.stack addArrangedSubview:[self activityGrid:activity]];
}

- (void)addHeaderWithScanned:(BOOL)scanned followers:(NSUInteger)scannedFollowers following:(NSUInteger)scannedFollowing {
    id me = IGTCurrentUser();
    NSString *username = [IGTSafeValue(me, @"username") description], *fullName = [IGTSafeValue(me, @"fullName") description];
    id followerCount = IGTSafeValue(me, @"followerCount"), followingCount = IGTSafeValue(me, @"followingCount");

    UIImageView *avatar = IGTPAAvatarView(IGTProfilePicURL(me), 96);
    avatar.layer.borderWidth = 2;
    avatar.layer.borderColor = kPALine.CGColor;

    UIStackView *nameRow = [[UIStackView alloc] initWithArrangedSubviews:@[IGTPALabel(fullName.length ? fullName : username ?: @"Your profile",
                                                                                      [UIFont systemFontOfSize:26 weight:UIFontWeightBold], IGTPalette(IGTPaletteText))]];
    nameRow.spacing = 8;
    nameRow.alignment = UIStackViewAlignmentCenter;
    if ([IGTSafeValue(me, @"isPrivate") boolValue]) {
        UIImageView *lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill"]];
        lock.tintColor = kPADim;
        [lock setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [nameRow addArrangedSubview:lock];
    }
    [nameRow addArrangedSubview:[UIView new]];

    NSArray *stats = @[
        @[followerCount ? [followerCount description] : (scanned ? @(scannedFollowers).description : @"–"), @"Followers"],
        @[followingCount ? [followingCount description] : (scanned ? @(scannedFollowing).description : @"–"), @"Following"],
        @[@(IGTFollowScanCount()).description, @"Scans"],
    ];
    UIStackView *statRow = [UIStackView new];
    statRow.distribution = UIStackViewDistributionFillEqually;
    for (NSArray *s in stats) {
        UIStackView *stat = [[UIStackView alloc] initWithArrangedSubviews:@[IGTPALabel(s[0], IGTPARounded(22, UIFontWeightSemibold), IGTPalette(IGTPaletteText)),
                                                                           IGTPALabel(s[1], [UIFont systemFontOfSize:15], kPADim)]];
        stat.axis = UILayoutConstraintAxisVertical;
        [statRow addArrangedSubview:stat];
    }

    UIStackView *info = [[UIStackView alloc] initWithArrangedSubviews:@[nameRow]];
    info.axis = UILayoutConstraintAxisVertical;
    if (username) [info addArrangedSubview:IGTPALabel([@"@" stringByAppendingString:username], [UIFont systemFontOfSize:18], kPADim)];
    [info addArrangedSubview:statRow];
    [info setCustomSpacing:10 afterView:info.arrangedSubviews[info.arrangedSubviews.count - 2]];

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[avatar, info]];
    header.spacing = 18;
    header.alignment = UIStackViewAlignmentCenter;
    [self.stack addArrangedSubview:header];
}

- (void)addScanButtonWithDate:(NSString *)date {
    BOOL running = IGTFollowScanRunning();
    UIButton *scan = [UIButton buttonWithType:UIButtonTypeSystem];
    [scan setAttributedTitle:[[NSAttributedString alloc] initWithString:running ? @"Scanning…" : @"Scan" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: running ? kPADim : IGTPalette(IGTPaletteText),
        NSUnderlineStyleAttributeName: @(running ? NSUnderlineStyleNone : NSUnderlineStyleSingle) }] forState:UIControlStateNormal];
    scan.backgroundColor = kPACard;
    scan.layer.cornerRadius = 28;
    scan.enabled = !running;
    [scan.heightAnchor constraintEqualToConstant:56].active = YES;
    [scan addAction:[UIAction actionWithHandler:^(UIAction *a) { IGTRunFollowScan(YES); }] forControlEvents:UIControlEventTouchUpInside];
    [self.stack addArrangedSubview:scan];

    NSString *note = running ? [NSString stringWithFormat:@"%@\nLoading slowly, like scrolling. You can leave this screen.", IGTFollowScanProgress() ?: @"Starting"]
                   : date ? [@"Scanned " stringByAppendingString:IGTPAWhen(date)] : @"Not scanned yet";
    UILabel *label = IGTPALabel(note, [UIFont systemFontOfSize:16], kPADim);
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    [self.stack addArrangedSubview:label];
    [self.stack setCustomSpacing:28 afterView:label];
}

- (UIView *)title:(NSString *)text action:(void (^)(void))action {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[IGTPALabel(text, [UIFont systemFontOfSize:26 weight:UIFontWeightBold], IGTPalette(IGTPaletteText))]];
    row.alignment = UIStackViewAlignmentLastBaseline;
    row.layoutMargins = UIEdgeInsetsMake(0, 4, 0, 4);
    row.layoutMarginsRelativeArrangement = YES;
    if (action) {
        UILabel *all = [UILabel new];
        all.attributedText = [[NSAttributedString alloc] initWithString:@"See All" attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:18], NSForegroundColorAttributeName: kPADim, NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle) }];
        [all setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        IGTPAOnTap(all, action);
        [row addArrangedSubview:[UIView new]];
        [row addArrangedSubview:all];
    }
    return row;
}

- (UIView *)cardTitle:(NSString *)title rows:(NSArray *)rows of:(NSUInteger)everyone scanned:(BOOL)scanned {
    UILabel *count = IGTPALabel(scanned ? @(rows.count).description : @"–", IGTPARounded(44, UIFontWeightSemibold), IGTPalette(IGTPaletteText));
    count.adjustsFontSizeToFitWidth = YES;
    count.minimumScaleFactor = 0.5;
    UIStackView *middle = [[UIStackView alloc] initWithArrangedSubviews:@[count,
        [IGTPARing ringWithFraction:scanned && everyone ? (double)rows.count / everyone : -1]]];
    middle.alignment = UIStackViewAlignmentCenter;
    middle.spacing = 8;

    UILabel *titleLabel = IGTPALabel(title, [UIFont systemFontOfSize:16], kPADim);
    titleLabel.adjustsFontSizeToFitWidth = YES;
    titleLabel.minimumScaleFactor = 0.7;
    UIStackView *card = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, middle]];
    card.axis = UILayoutConstraintAxisVertical;
    card.spacing = 10;
    card.layoutMargins = UIEdgeInsetsMake(18, 18, 18, 18);
    card.layoutMarginsRelativeArrangement = YES;
    card.backgroundColor = kPACard;
    card.layer.cornerRadius = 26;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    if (!rows.count) return card;

    UIView *faces = [UIView new];
    NSUInteger shown = MIN(rows.count, (NSUInteger)3);
    for (NSUInteger i = 0; i < shown; i++) {
        UIImageView *face = IGTPAAvatarView(rows[i][2], 30);
        face.layer.borderWidth = 1.5;
        face.layer.borderColor = kPACard.CGColor;
        face.translatesAutoresizingMaskIntoConstraints = NO;
        [faces addSubview:face];
        [face.leadingAnchor constraintEqualToAnchor:faces.leadingAnchor constant:i * 22].active = YES;
        [face.centerYAnchor constraintEqualToAnchor:faces.centerYAnchor].active = YES;
    }
    [faces.widthAnchor constraintEqualToConstant:30 + (shown - 1) * 22].active = YES;
    [faces.heightAnchor constraintEqualToConstant:30].active = YES;
    UILabel *review = IGTPALabel(@"Review", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], IGTPalette(IGTPaletteText));
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]]];
    chevron.tintColor = IGTPalette(IGTPaletteText);
    UIStackView *bottom = [[UIStackView alloc] initWithArrangedSubviews:@[faces, [UIView new], review, chevron]];
    bottom.alignment = UIStackViewAlignmentCenter;
    bottom.spacing = 6;
    [card addArrangedSubview:bottom];
    __weak IGTPAController *weak = self;
    IGTPAOnTap(card, ^{ IGTPAShowList(weak.navigationController, title, @[ @{ @"title": title, @"rows": rows } ]); });
    return card;
}

// Two columns of activity counts on one card; 1pt gaps show the card's line color as separators.
- (UIView *)activityGrid:(NSArray<NSDictionary *> *)activity {
    UIStackView *grid = [UIStackView new];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 1;
    grid.backgroundColor = kPALine;
    grid.layer.cornerRadius = 26;
    grid.layer.cornerCurve = kCACornerCurveContinuous;
    grid.clipsToBounds = YES;
    __weak IGTPAController *weak = self;
    for (NSUInteger i = 0; i < activity.count; i += 2) {
        UIStackView *row = [UIStackView new];
        row.spacing = 1;
        row.distribution = UIStackViewDistributionFillEqually;
        for (NSDictionary *item in [activity subarrayWithRange:NSMakeRange(i, 2)]) {
            UIStackView *cell = [[UIStackView alloc] initWithArrangedSubviews:@[
                IGTPALabel(@([item[@"rows"] count]).description, IGTPARounded(24, UIFontWeightSemibold), IGTPalette(IGTPaletteText)),
                IGTPALabel(item[@"title"], [UIFont systemFontOfSize:16], kPADim)]];
            cell.axis = UILayoutConstraintAxisVertical;
            cell.spacing = 2;
            cell.layoutMargins = UIEdgeInsetsMake(18, 20, 18, 12);
            cell.layoutMarginsRelativeArrangement = YES;
            cell.backgroundColor = kPACard;
            IGTPAOnTap(cell, ^{ IGTPAShowList(weak.navigationController, item[@"title"], @[item]); });
            [row addArrangedSubview:cell];
        }
        [grid addArrangedSubview:row];
    }
    return grid;
}
@end

UIViewController *IGTProfileAnalyzerViewController(void) { return [IGTPAController new]; }

NSDictionary *IGTProfileAnalyzerRow(NSDictionary *menuRow) {
    NSMutableDictionary *row = [menuRow mutableCopy];
    row[@"action"] = [^(UINavigationController *nav) { [nav pushViewController:[IGTPAController new] animated:YES]; } copy];
    return row;
}
