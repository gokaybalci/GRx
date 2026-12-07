// Settings: schema (single source of truth for defaults and UI), storage, and the settings screen.
// Open it from the IGG button on your own profile, the launch banner, a Home-tab long-press,
// or a 3-finger long-press anywhere.
#import "IGT.h"

NSString *const IGTSettingsChangedNotification = @"IGGSettingsChanged";
static NSString *const kPrefix = @"igg.";

typedef NSArray<NSArray<NSString *> *> *(^IGTChoices)(void); // rows of @[value, label]

// Chat theme presets: id, label, background, accent.
static NSArray<NSArray<NSString *> *> *IGTChatThemePresets(void) {
    return @[
        @[@"midnight", @"Midnight", @"#0B1020", @"#7C9CFF"],
        @[@"ocean", @"Ocean", @"#0E3A4F", @"#4FD1C5"],
        @[@"forest", @"Forest", @"#14261C", @"#7BD389"],
        @[@"sunset", @"Sunset", @"#2B1320", @"#FF8A5B"],
        @[@"rose", @"Rose", @"#FFF1F3", @"#E0497A"],
        @[@"paper", @"Paper", @"#FAF7F0", @"#8A6D3B"],
    ];
}

static NSArray<NSDictionary *> *IGTSchema(void) {
    static NSArray *schema;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        IGTChoices appearance = ^{ return @[@[@"system", @"System"], @[@"light", @"Light"], @[@"dark", @"Dark"]]; };
        IGTChoices fonts = ^{
            NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"System (default)"]];
            for (NSString *f in [UIFont.familyNames sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
                [rows addObject:@[f, f]];
            return (NSArray *)rows;
        };
        IGTChoices icons = ^{
            NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"", @"Default"]];
            NSDictionary *alt = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"][@"CFBundleAlternateIcons"];
            for (NSString *name in [alt.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
                [rows addObject:@[name, name]];
            return (NSArray *)rows;
        };
        IGTChoices speeds = ^{
            return @[@[@"1", @"Normal"], @[@"1.25", @"1.25×"], @[@"1.5", @"1.5×"], @[@"1.75", @"1.75×"], @[@"2", @"2×"], @[@"0.75", @"0.75×"]];
        };
        IGTChoices qualities = ^{
            return @[@[@"best", @"Best"], @[@"smaller", @"Smaller file"]];
        };
        IGTChoices reelLimits = ^{
            return @[@[@"0", @"Off"], @[@"25", @"25 a day"], @[@"50", @"50 a day"], @[@"100", @"100 a day"], @[@"200", @"200 a day"]];
        };
        IGTChoices chatThemes = ^{
            NSMutableArray *rows = [NSMutableArray arrayWithObject:@[@"default", @"Instagram default"]];
            for (NSArray *p in IGTChatThemePresets()) [rows addObject:@[p[0], p[1]]];
            [rows addObject:@[@"custom", @"Custom (colors below)"]];
            return (NSArray *)rows;
        };
        // Defaults are the owner's preferences.
        schema = @[
            @{ @"title": @"Appearance",
               @"footer": @"App font applies after you restart Instagram. Chat themes apply to chats you open next.",
               @"items": @[
                   @{ @"key": @"appearance", @"title": @"Light or dark", @"default": @"system", @"choices": appearance },
                   @{ @"key": @"trueBlack", @"title": @"Pure black in dark mode", @"default": @YES },
                   @{ @"key": @"appFont", @"title": @"App font", @"default": @"", @"choices": fonts },
                   @{ @"key": @"googleFonts", @"title": @"Get more fonts", @"action": @YES },
                   @{ @"key": @"appIcon", @"title": @"App icon", @"default": @"", @"choices": icons },
                   @{ @"key": @"chatTheme", @"title": @"Chat theme", @"default": @"default", @"choices": chatThemes },
                   @{ @"key": @"chatThemeBackground", @"title": @"Custom theme background", @"default": @"#101828", @"color": @YES },
                   @{ @"key": @"chatThemeAccent", @"title": @"Custom theme accent", @"default": @"#8B5CF6", @"color": @YES },
               ] },
            @{ @"title": @"Feed",
               @"items": @[
                   @{ @"key": @"downloadButton", @"title": @"Download button (feed posts; long-press comment on reels)", @"default": @YES },
                   @{ @"key": @"confirmDownloads", @"title": @"Ask before saving", @"default": @YES },
                   @{ @"key": @"downloadQuality", @"title": @"Video quality", @"default": @"best", @"choices": qualities },
                   @{ @"key": @"hideSponsoredFeed", @"title": @"Hide sponsored posts", @"default": @YES },
                   @{ @"key": @"hideSuggestedUsers", @"title": @"Hide suggested accounts", @"default": @YES },
                   @{ @"key": @"hideMetaAI", @"title": @"Hide Meta AI on posts", @"default": @YES },
                   @{ @"key": @"copyComments", @"title": @"Long-press a comment to copy it", @"default": @YES },
                   @{ @"key": @"disableFeedAutoplay", @"title": @"Don't autoplay videos", @"default": @NO },
                   @{ @"key": @"confirmLikes", @"title": @"Confirm likes", @"default": @NO },
                   @{ @"key": @"confirmReposts", @"title": @"Confirm reposts", @"default": @NO },
               ] },
            @{ @"title": @"Reels",
               @"items": @[
                   @{ @"key": @"hideReelsAds", @"title": @"Hide ads", @"default": @YES },
                   @{ @"key": @"hideExploreAds", @"title": @"Hide ads in Explore", @"default": @YES },
                   @{ @"key": @"reelsAutoAdvance", @"title": @"Play the next reel when one ends", @"default": @YES },
                   @{ @"key": @"reelsDailyLimit", @"title": @"Daily reels limit", @"default": @"0", @"choices": reelLimits },
                   @{ @"key": @"videoSpeed", @"title": @"Video speed (restart to apply)", @"default": @"1", @"choices": speeds },
                   @{ @"key": @"confirmReelLikes", @"title": @"Confirm likes", @"default": @NO },
               ] },
            @{ @"title": @"Stories",
               @"footer": @"With stories kept unseen, the eye button marks the story you're on as seen.",
               @"items": @[
                   @{ @"key": @"storyButtons", @"title": @"Download and mark-seen buttons", @"default": @YES },
                   @{ @"key": @"noStorySeen", @"title": @"Don't mark stories seen", @"default": @YES },
                   @{ @"key": @"markSeenOnStoryLike", @"title": @"Mark seen when I like", @"default": @YES },
                   @{ @"key": @"hideStoryAds", @"title": @"Skip ads", @"default": @YES },
                   @{ @"key": @"confirmStoryLikes", @"title": @"Confirm likes", @"default": @NO },
               ] },
            @{ @"title": @"Messages",
               @"footer": @"To stop read receipts, use Instagram's own Settings › Messages › Read receipts.",
               @"items": @[
                   @{ @"key": @"hideTyping", @"title": @"Hide that I'm typing", @"default": @YES },
                   @{ @"key": @"confirmCalls", @"title": @"Confirm calls", @"default": @YES },
                   @{ @"key": @"hideChatCallButtons", @"title": @"Hide call buttons in chats", @"default": @YES },
                   @{ @"key": @"hideBlendButton", @"title": @"Hide the Blend button", @"default": @YES },
               ] },
            @{ @"title": @"Threads",
               @"items": @[
                   @{ @"key": @"hideThreadsPosts", @"title": @"Hide Threads posts in the feed", @"default": @YES },
                   @{ @"key": @"hideThreadsNotifications", @"title": @"Hide Threads notifications in Activity", @"default": @YES },
                   @{ @"key": @"hideThreadsButton", @"title": @"Hide the Threads button on profiles", @"default": @YES },
               ] },
            @{ @"title": @"Profiles & links",
               @"items": @[
                   @{ @"key": @"profilePhotoZoom", @"title": @"Double-tap a profile photo to enlarge it", @"default": @YES },
                   @{ @"key": @"openLinksInBrowser", @"title": @"Open web links in Safari", @"default": @YES },
               ] },
            @{ @"title": @"Followers",
               @"footer": @"IGG checks your followers once a day while Instagram is open, slowly, like scrolling the list. Accounts over 10,000 followers can't be tracked. Nothing is sent anywhere.",
               @"items": @[
                   @{ @"key": @"followsYouLabel", @"title": @"Show \"Follows you\" on profiles", @"default": @YES },
                   @{ @"key": @"followTracker", @"title": @"Track unfollowers", @"default": @YES },
                   @{ @"key": @"followReport", @"title": @"Unfollowers and not following back", @"action": @YES },
                   @{ @"key": @"followScanNow", @"title": @"Check now", @"action": @YES },
                   @{ @"key": @"followReset", @"title": @"Reset follower data", @"action": @YES },
               ] },
            @{ @"title": @"Tab bar",
               @"items": @[
                   @{ @"key": @"hideTabExplore", @"title": @"Hide Explore", @"default": @NO },
                   @{ @"key": @"hideTabReels", @"title": @"Hide Reels", @"default": @NO },
                   @{ @"key": @"hideTabCreate", @"title": @"Hide Create", @"default": @NO },
                   @{ @"key": @"hideTabInbox", @"title": @"Hide Messages", @"default": @NO },
               ] },
            @{ @"title": @"Debug",
               @"footer": @"Share log sends IGG.log (skipped hooks, feed item types) to any app, e.g. AirDrop or Notes. Export settings saves your IGG settings as a .plist in Files.",
               @"items": @[
                   @{ @"key": @"hideBetaNag", @"title": @"Hide the TestFlight update screen", @"default": @YES },
                   @{ @"key": @"keychainFix", @"title": @"Keep me logged in (keychain + app group fix)", @"default": @YES },
                   @{ @"key": @"launchBanner", @"title": @"Show the IGG banner at launch", @"default": @NO },
                   @{ @"key": @"debugLogging", @"title": @"Log screen changes and feed item types", @"default": @NO },
                   @{ @"key": @"shareLog", @"title": @"Share log", @"action": @YES },
                   @{ @"key": @"exportSettings", @"title": @"Export settings to Files", @"action": @YES },
               ] },
        ];
    });
    return schema;
}

static NSString *IGTKey(NSString *key) { return [kPrefix stringByAppendingString:key]; }

BOOL IGTFlag(NSString *key) { return [NSUserDefaults.standardUserDefaults boolForKey:IGTKey(key)]; }

NSString *IGTString(NSString *key) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:IGTKey(key)];
    return [v isKindOfClass:NSString.class] ? v : @"";
}

NSDictionary *IGTChatThemeColors(void) {
    NSString *theme = IGTString(@"chatTheme");
    NSString *bg = nil, *accent = nil;
    if ([theme isEqualToString:@"custom"]) {
        bg = IGTString(@"chatThemeBackground");
        accent = IGTString(@"chatThemeAccent");
    }
    for (NSArray *p in IGTChatThemePresets()) if ([p[0] isEqualToString:theme]) { bg = p[2]; accent = p[3]; }
    UIColor *b = IGTColorFromHex(bg), *a = IGTColorFromHex(accent);
    return (b && a) ? @{ @"background": b, @"accent": a } : nil;
}

static void IGTApplyAppearance(UIWindow *w) {
    NSString *mode = IGTString(@"appearance");
    w.overrideUserInterfaceStyle = [mode isEqualToString:@"dark"] ? UIUserInterfaceStyleDark
        : [mode isEqualToString:@"light"] ? UIUserInterfaceStyleLight : UIUserInterfaceStyleUnspecified;
}

static void IGTForEachWindow(void (^block)(UIWindow *)) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)scene).windows) block(w);
}

void IGTSet(NSString *key, id value) {
    [NSUserDefaults.standardUserDefaults setObject:value forKey:IGTKey(key)];
    if ([key isEqualToString:@"appearance"]) IGTForEachWindow(^(UIWindow *w) { IGTApplyAppearance(w); });
    if ([key isEqualToString:@"appIcon"]) {
        UIApplication *app = UIApplication.sharedApplication;
        if (!app.supportsAlternateIcons) { IGTToast(@"This install can't change its icon"); return; }
        [app setAlternateIconName:([value length] ? value : nil) completionHandler:^(NSError *err) {
            if (err) dispatch_async(dispatch_get_main_queue(), ^{ IGTToast(err.localizedDescription); });
        }];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:IGTSettingsChangedNotification object:key];
}

#pragma mark - Screens

@interface IGTChoiceController : UITableViewController
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *rows;
@end

@implementation IGTChoiceController
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.backgroundColor = UIColor.blackColor; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return self.rows.count; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    return [self.key isEqualToString:@"appIcon"] ? 64 : UITableViewAutomaticDimension;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSArray<NSString *> *row = self.rows[ip.row];
    cell.textLabel.text = row[1];
    if ([self.key isEqualToString:@"appIcon"]) {
        cell.imageView.image = IGTAppIconImage(row[0]);
        cell.imageView.layer.cornerRadius = 9;
        cell.imageView.clipsToBounds = YES;
    }
    if ([self.key isEqualToString:@"appFont"] && row[0].length) {
        UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{ UIFontDescriptorFamilyAttribute: row[0] }];
        cell.textLabel.font = [UIFont fontWithDescriptor:d size:17];
    }
    cell.accessoryType = [row[0] isEqualToString:IGTString(self.key)] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    IGTSet(self.key, self.rows[ip.row][0]);
    [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface IGTSettingsController : UITableViewController
@end

@implementation IGTSettingsController
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"IGG";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = UIColor.blackColor; // OLED black
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(done)];
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }

- (NSDictionary *)itemAt:(NSIndexPath *)ip { return IGTSchema()[ip.section][@"items"][ip.row]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return IGTSchema().count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [IGTSchema()[s][@"items"] count]; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return IGTSchema()[s][@"title"]; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s { return IGTSchema()[s][@"footer"]; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = [self itemAt:ip];
    NSString *key = item[@"key"];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text = item[@"title"];
    cell.textLabel.numberOfLines = 0;
    if (item[@"action"]) {
        cell.textLabel.textColor = self.view.tintColor;
    } else if (item[@"choices"]) {
        NSString *current = IGTString(key);
        for (NSArray *row in ((IGTChoices)item[@"choices"])()) if ([row[0] isEqualToString:current]) cell.detailTextLabel.text = row[1];
        if ([key isEqualToString:@"appIcon"]) {
            cell.imageView.image = IGTAppIconImage(current);
            cell.imageView.layer.cornerRadius = 7;
            cell.imageView.clipsToBounds = YES;
        }
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (item[@"color"]) {
        UIColorWell *well = [[UIColorWell alloc] initWithFrame:CGRectMake(0, 0, 32, 32)];
        well.supportsAlpha = NO;
        well.selectedColor = IGTColorFromHex(IGTString(key));
        __weak UIColorWell *weakWell = well;
        [well addAction:[UIAction actionWithHandler:^(UIAction *a) {
            NSString *hex = IGTHexFromColor(weakWell.selectedColor);
            if (hex) IGTSet(key, hex);
        }] forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = well;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        UISwitch *sw = [UISwitch new];
        sw.on = IGTFlag(key);
        __weak UISwitch *weakSwitch = sw;
        [sw addAction:[UIAction actionWithHandler:^(UIAction *a) { IGTSet(key, @(weakSwitch.isOn)); }]
            forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = [self itemAt:ip];
    [tv deselectRowAtIndexPath:ip animated:YES];
    if ([item[@"key"] isEqualToString:@"shareLog"]) {
        NSURL *log = IGTLogFileURL();
        if (![NSFileManager.defaultManager fileExistsAtPath:log.path]) { IGTToast(@"No log yet"); return; }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[log] applicationActivities:nil];
        share.popoverPresentationController.sourceView = [tv cellForRowAtIndexPath:ip];
        [self presentViewController:share animated:YES completion:nil];
        return;
    }
    if ([item[@"key"] isEqualToString:@"exportSettings"]) {
        NSMutableDictionary *settings = [NSMutableDictionary dictionary];
        for (NSDictionary *section in IGTSchema())
            for (NSDictionary *it in section[@"items"]) {
                id v = it[@"action"] ? nil : [NSUserDefaults.standardUserDefaults objectForKey:IGTKey(it[@"key"])];
                if (v) settings[it[@"key"]] = v;
            }
        NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"IGG-settings.plist"];
        NSError *err;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:settings format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
        if (![data writeToURL:url options:NSDataWritingAtomic error:&err]) { IGTToast(err.localizedDescription); return; }
        [self presentViewController:[[UIDocumentPickerViewController alloc] initForExportingURLs:@[url] asCopy:YES] animated:YES completion:nil];
        return;
    }
    if ([item[@"key"] isEqualToString:@"googleFonts"]) {
        [self.navigationController pushViewController:IGTGoogleFontsViewController() animated:YES];
        return;
    }
    if ([item[@"key"] isEqualToString:@"followReport"]) { IGTShowFollowReport(self.navigationController); return; }
    if ([item[@"key"] isEqualToString:@"followScanNow"]) { IGTRunFollowScan(YES); return; }
    if ([item[@"key"] isEqualToString:@"followReset"]) {
        IGTConfirm(@"Delete all saved follower scans?", @"Delete", ^{ IGTResetFollowData(); IGTToast(@"Follower data deleted"); });
        return;
    }
    if (!item[@"choices"]) return;
    IGTChoiceController *vc = [[IGTChoiceController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    vc.title = item[@"title"];
    vc.key = item[@"key"];
    vc.rows = ((IGTChoices)item[@"choices"])();
    [self.navigationController pushViewController:vc animated:YES];
}
@end

void IGTOpenSettings(void) {
    UIViewController *top = IGTTopViewController();
    if (!top) return;
    if ([top isKindOfClass:UINavigationController.class]
        && [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:IGTSettingsController.class]) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[IGTSettingsController new]];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; // black background needs light text
    [top presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Startup

static char kWindowGestureKey;

// Proof that IGG loaded, and a way into settings that needs no Instagram hook: tap the banner.
static void IGTShowLaunchBanner(UIWindow *window) {
    UILabel *banner = [UILabel new];
    banner.text = [NSString stringWithFormat:@"IGG %@ · %d hooks on, %d skipped · Tap for settings (or IGG on your profile)",
                   @IGG_VERSION, gIGTHooksOn, gIGTHooksSkipped];
    banner.textColor = UIColor.whiteColor;
    banner.backgroundColor = [UIColor colorWithRed:0.35 green:0.2 blue:0.75 alpha:0.95];
    banner.textAlignment = NSTextAlignmentCenter;
    banner.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    banner.numberOfLines = 0;
    banner.layer.cornerRadius = 12;
    banner.clipsToBounds = YES;
    banner.userInteractionEnabled = YES;
    CGFloat width = window.bounds.size.width - 32;
    CGSize size = [banner sizeThatFits:CGSizeMake(width - 24, CGFLOAT_MAX)];
    banner.frame = CGRectMake(16, window.safeAreaInsets.top + 8, width, size.height + 20);
    IGTBlockTarget *target = [IGTBlockTarget new];
    __weak UILabel *weakBanner = banner;
    target.block = ^(id g) { [weakBanner removeFromSuperview]; IGTOpenSettings(); };
    [banner addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)]];
    objc_setAssociatedObject(banner, &kWindowGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addSubview:banner];
    [UIView animateWithDuration:0.4 delay:8 options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ banner.alpha = 0; } completion:^(BOOL done) { [banner removeFromSuperview]; }];
}

// Appearance override, plus the 3-finger long-press fallback that works even if every hook is skipped.
static void IGTSetUpWindow(UIWindow *w) {
    IGTApplyAppearance(w);
    static BOOL bannerShown;
    if (!bannerShown && IGTFlag(@"launchBanner")) {
        bannerShown = YES;
        __weak UIWindow *weakWindow = w;
        // Wait for Instagram's launch UI to settle so the banner lands on top.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIWindow *key = IGTKeyWindow() ?: weakWindow;
            if (key) IGTShowLaunchBanner(key);
        });
    }
    if (objc_getAssociatedObject(w, &kWindowGestureKey)) return;
    IGTBlockTarget *target = [IGTBlockTarget new];
    target.block = ^(UILongPressGestureRecognizer *g) { if (g.state == UIGestureRecognizerStateBegan) IGTOpenSettings(); };
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    press.numberOfTouchesRequired = 3;
    press.cancelsTouchesInView = NO;
    [w addGestureRecognizer:press];
    objc_setAssociatedObject(w, &kWindowGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

__attribute__((constructor)) static void IGTSettingsInit(void) {
    if (IGTIsExtension()) { IGTLog(@"loaded, IGG %s", IGG_VERSION); return; }
    NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
    for (NSDictionary *section in IGTSchema())
        for (NSDictionary *item in section[@"items"]) if (item[@"default"]) defaults[IGTKey(item[@"key"])] = item[@"default"];
    [NSUserDefaults.standardUserDefaults registerDefaults:defaults];
    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) { IGTSetUpWindow(n.object); }];
    IGTLog(@"loaded, IGG %s, Instagram %@", IGG_VERSION, NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]);
}
