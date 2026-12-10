// Settings: storage, the main menu, and the screen that draws every page. Each page's rows live in
// Pages/<Name>.mm (see the page format in IGT.h).
// Open it from the GRx button on your own profile, the launch banner, a Home-tab long-press,
// or a 3-finger long-press anywhere.
#import "IGT.h"

NSString *const IGTSettingsChangedNotification = @"GRxSettingsChanged";
static NSString *const kPrefix = @"grx.";

void IGTAskRestart(NSString *message) {
    IGTConfirm(message, @"Close Instagram", ^{
        [NSUserDefaults.standardUserDefaults synchronize];
        UIApplication *app = UIApplication.sharedApplication;
        if ([app respondsToSelector:@selector(suspend)]) [app performSelector:@selector(suspend)];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ exit(0); });
    });
}

static NSString *IGTKey(NSString *key) { return [kPrefix stringByAppendingString:key]; }

BOOL IGTFlag(NSString *key) { return [NSUserDefaults.standardUserDefaults boolForKey:IGTKey(key)]; }

NSString *IGTString(NSString *key) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:IGTKey(key)];
    return [v isKindOfClass:NSString.class] ? v : @"";
}

double IGTNumber(NSString *key) { return [NSUserDefaults.standardUserDefaults doubleForKey:IGTKey(key)]; }

NSString *IGTOnOff(NSString *key) { return IGTFlag(key) ? @"On" : @"Off"; }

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

#pragma mark - Main menu

static NSDictionary *IGTMenuRow(NSString *title, NSString *icon, NSString *subtitle, IGTPageBlock page) {
    NSMutableDictionary *row = [@{ @"title": title, @"icon": icon, @"page": [page copy] } mutableCopy];
    if (subtitle) row[@"subtitle"] = subtitle;
    return row;
}

static NSArray<NSDictionary *> *IGTRootPage(void) {
    return @[
        @{ @"items": @[
            @{ @"title": @"Account", @"icon": @"person.crop.circle", @"page": [^{ return IGTAccountPage(); } copy],
               @"detail": [^{ return IGTAccountName() ?: @"Log In"; } copy] },
        ] },
        @{ @"items": @[
            IGTMenuRow(@"Privacy", @"eye.slash", @"Seen receipts, typing, screenshots", ^{ return IGTPrivacyPage(); }),
            IGTMenuRow(@"Downloads", @"arrow.down.circle", @"Action buttons, quality, auto-save", ^{ return IGTDownloadsPage(); }),
            IGTMenuRow(@"Ads & Clutter", @"megaphone", @"Ads, suggestions, buttons you don't use", ^{ return IGTAdsPage(); }),
            IGTMenuRow(@"Filters", @"line.3.horizontal.decrease.circle", @"Hide posts by date, AI label, words and more", ^{ return IGTFiltersPage(); }),
            IGTMenuRow(@"Confirmations", @"hand.raised", @"Ask before likes, follows and calls", ^{ return IGTConfirmationsPage(); }),
        ] },
        @{ @"title": @"Instagram", @"items": @[
            IGTMenuRow(@"Feed", @"rectangle.portrait", nil, ^{ return IGTFeedPage(); }),
            IGTMenuRow(@"Reels", @"play.rectangle", nil, ^{ return IGTReelsPage(); }),
            IGTMenuRow(@"Stories", @"circle.dashed", nil, ^{ return IGTStoriesPage(); }),
            IGTMenuRow(@"Messages", @"paperplane", nil, ^{ return IGTMessagesPage(); }),
        ] },
        @{ @"title": @"People", @"items": @[
            IGTMenuRow(@"Profiles", @"person", nil, ^{ return IGTProfilesPage(); }),
            IGTProfileAnalyzerRow(IGTMenuRow(@"Profile Analyzer", @"person.crop.square", nil, ^{ return IGTProfileAnalyzerPage(); })),
            @{ @"title": @"Stories Archive", @"icon": @"clock.arrow.circlepath", @"page": [^{ return IGTStoriesArchivePage(); } copy], @"detail": [^{ return IGTOnOff(@"keepStoryViewers"); } copy] },
        ] },
        @{ @"title": @"App", @"items": @[
            IGTMenuRow(@"Interface", @"rectangle.3.group", nil, ^{ return IGTInterfacePage(); }),
            @{ @"title": @"Themes", @"icon": @"paintpalette", @"page": [^{ return IGTThemesPage(); } copy], @"detail": [^{ return IGTCurrentThemeName(); } copy] },
            IGTMenuRow(@"General", @"gearshape", nil, ^{ return IGTGeneralPage(); }),
            IGTMenuRow(@"GRx", @"wrench.and.screwdriver", nil, ^{ return IGTAboutPage(); }),
        ] },
    ];
}

// Every item on every page, sub-pages included. Depth-limited: "See Also" rows link pages in cycles.
static void IGTWalk(NSArray<NSDictionary *> *sections, NSString *pageTitle, int depth,
                    void (^visit)(NSDictionary *item, NSString *pageTitle)) {
    for (NSDictionary *section in sections)
        for (NSDictionary *item in section[@"items"]) {
            visit(item, pageTitle);
            if (item[@"page"] && depth < 3) IGTWalk(((IGTPageBlock)item[@"page"])(), item[@"title"], depth + 1, visit);
        }
}

NSDictionary *IGTSettingsSnapshot(void) {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    IGTWalk(IGTRootPage(), nil, 0, ^(NSDictionary *it, NSString *page) {
        id v = it[@"default"] ? [NSUserDefaults.standardUserDefaults objectForKey:IGTKey(it[@"key"])] : nil;
        if (v) settings[it[@"key"]] = v;
    });
    // Saved themes aren't rows; back them up too (only when set, so restoring can't wipe another install's themes).
    for (NSString *k in @[@"themes", @"currentTheme"])
        if (IGTString(k).length) settings[k] = IGTString(k);
    return settings;
}

void IGTExportSettings(UIViewController *from) {
    NSDictionary *settings = IGTSettingsSnapshot();
    NSDateFormatter *stamp = [NSDateFormatter new];
    stamp.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    stamp.dateFormat = @"yyyy-MM-dd HH.mm"; // sorts by date in Files; no ":" (not allowed in file names)
    NSString *name = [NSString stringWithFormat:@"GRx-settings %@.plist", [stamp stringFromDate:NSDate.date]];
    NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:name];
    NSError *err;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:settings format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
    if (![data writeToURL:url options:NSDataWritingAtomic error:&err]) { IGTToast(err.localizedDescription); return; }
    [from presentViewController:[[UIDocumentPickerViewController alloc] initForExportingURLs:@[url] asCopy:YES] animated:YES completion:nil];
}

#pragma mark - Look

UIColor *IGTRGB(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:1];
}
UIColor *IGTMixColors(UIColor *a, UIColor *b, CGFloat t) {
    CGFloat ar, ag, ab, aa, br, bg, bb, ba;
    [a getRed:&ar green:&ag blue:&ab alpha:&aa];
    [b getRed:&br green:&bg blue:&bb alpha:&ba];
    return [UIColor colorWithRed:ar + (br - ar) * t green:ag + (bg - ag) * t blue:ab + (bb - ab) * t alpha:1];
}

// The theme's colors while Theme Colors Everywhere is on, else GRx's own dark look.
static UIColor *IGTThemeBackground(void) { return IGTFlag(@"themeColors") ? IGTChatThemeColors()[@"background"] : nil; }

BOOL IGTSettingsIsLight(void) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *bg = IGTThemeBackground();
    return bg && [bg getRed:&r green:&g blue:&b alpha:&a] && 0.299 * r + 0.587 * g + 0.114 * b >= 0.5;
}

UIColor *IGTPalette(IGTPaletteKind kind) {
    UIColor *bg = IGTThemeBackground(), *accent = bg ? IGTChatThemeColors()[@"accent"] : nil;
    if (!bg) {
        switch (kind) {
            case IGTPaletteBackground: return IGTRGB(0x0E1115);
            case IGTPaletteCard: return IGTRGB(0x1C1F24);
            case IGTPaletteDim: return IGTRGB(0x8D9299);
            case IGTPaletteText: return UIColor.whiteColor;
            case IGTPaletteTile: return IGTRGB(0x343940);
            case IGTPaletteLine: return IGTRGB(0x2E3238);
            case IGTPaletteOn: return UIColor.whiteColor;
            case IGTPaletteThumb: return IGTRGB(0x0B0B0C);
            case IGTPaletteOffTrack: return IGTRGB(0x4A4E55);
        }
    }
    BOOL light = IGTSettingsIsLight();
    UIColor *text = light ? IGTRGB(0x1A1A1C) : UIColor.whiteColor;
    switch (kind) {
        case IGTPaletteBackground: return bg;
        case IGTPaletteCard: return light ? IGTMixColors(bg, UIColor.whiteColor, 0.6) : IGTMixColors(bg, text, 0.07);
        case IGTPaletteDim: return IGTMixColors(bg, text, 0.55);
        case IGTPaletteText: return text;
        case IGTPaletteTile: return IGTMixColors(bg, text, light ? 0.1 : 0.14);
        case IGTPaletteLine: return IGTMixColors(bg, text, 0.12);
        case IGTPaletteOn: return accent ?: text;
        case IGTPaletteThumb: return UIColor.whiteColor;
        case IGTPaletteOffTrack: return IGTMixColors(bg, text, 0.25);
    }
    return text;
}
#define kIGTBackground IGTPalette(IGTPaletteBackground)
#define kIGTCard IGTPalette(IGTPaletteCard)
#define kIGTDim IGTPalette(IGTPaletteDim)
#define kIGTText IGTPalette(IGTPaletteText)

// Inset-grouped cell with Regram-style round cards: the table picks which corners, we pick the radius.
@interface IGTCell : UITableViewCell
@end
@implementation IGTCell
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.layer.cornerRadius > 0) self.layer.cornerRadius = 26;
}
@end

// Title with an optional gray "New" pill after it.
static NSAttributedString *IGTRowTitle(NSString *title, NSString *badge, UIColor *color, UIFont *font) {
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:title ?: @""
        attributes:@{ NSFontAttributeName: font, NSForegroundColorAttributeName: color }];
    if (!badge.length) return s;
    UIFont *pillFont = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    CGSize text = [badge sizeWithAttributes:@{ NSFontAttributeName: pillFont }];
    CGSize size = CGSizeMake(ceil(text.width) + 16, ceil(text.height) + 6);
    UIImage *pill = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [IGTRGB(0x34383E) setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:size.height / 2] fill];
        [badge drawAtPoint:CGPointMake(8, 3) withAttributes:@{ NSFontAttributeName: pillFont, NSForegroundColorAttributeName: UIColor.whiteColor }];
    }];
    NSTextAttachment *a = [NSTextAttachment new];
    a.image = pill;
    a.bounds = CGRectMake(0, (font.capHeight - size.height) / 2, size.width, size.height);
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"  "]];
    [s appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
    return s;
}

// Gray value text plus a chevron, as one accessory view.
static UIView *IGTChevron(NSString *detail) {
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]];
    chevron.tintColor = kIGTDim;
    UILabel *label = [UILabel new];
    label.text = detail;
    label.textColor = kIGTDim;
    label.font = [UIFont systemFontOfSize:17];
    [label sizeToFit];
    CGFloat lw = MIN(label.bounds.size.width, 160), gap = detail.length ? 12 : 0;
    CGFloat h = MAX(label.bounds.size.height, chevron.bounds.size.height);
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, lw + gap + chevron.bounds.size.width, h)];
    label.frame = CGRectMake(0, (h - label.bounds.size.height) / 2, lw, label.bounds.size.height);
    chevron.frame = CGRectMake(lw + gap, (h - chevron.bounds.size.height) / 2, chevron.bounds.size.width, chevron.bounds.size.height);
    [box addSubview:label];
    [box addSubview:chevron];
    return box;
}

static UIBarButtonItem *IGTCircleButton(NSString *symbol, id target, SEL action) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17
        weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    b.tintColor = kIGTText;
    b.backgroundColor = kIGTCard;
    b.layer.cornerRadius = 20;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [kIGTText colorWithAlphaComponent:0.12].CGColor;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintEqualToConstant:40].active = YES;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    return [[UIBarButtonItem alloc] initWithCustomView:b];
}

// A row icon as a blocky tile: the filled symbol (when there is one) on a rounded gray square.
static UIImage *IGTIconTile(NSString *name, UIColor *tint) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%@", name, tint];
    UIImage *tile = [cache objectForKey:cacheKey];
    if (tile) return tile;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [UIImage systemImageNamed:[name stringByAppendingString:@".fill"] withConfiguration:cfg]
        ?: [UIImage systemImageNamed:name withConfiguration:cfg];
    glyph = [glyph imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize size = CGSizeMake(32, 32);
    tile = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [IGTPalette(IGTPaletteTile) setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:8] fill];
        CGSize g = glyph.size;
        [glyph drawInRect:CGRectMake((size.width - g.width) / 2, (size.height - g.height) / 2, g.width, g.height)];
    }];
    [cache setObject:tile forKey:cacheKey];
    return tile;
}

static UILabel *IGTSectionLabel(NSString *text, BOOL header) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.numberOfLines = 0;
    l.textColor = kIGTDim;
    l.font = header ? [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold] : [UIFont systemFontOfSize:14];
    return l;
}

#pragma mark - Page screen

// A pick-one list for a choices item, as a page.
static NSArray<NSDictionary *> *IGTChoicePage(NSDictionary *item) {
    NSString *key = item[@"key"];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray<NSString *> *c in ((IGTChoices)item[@"choices"])()) {
        NSString *value = c[0];
        NSMutableDictionary *row = [@{ @"title": c[1], @"check": @([value isEqualToString:IGTString(key)]),
            @"action": [^(UINavigationController *nav) { IGTSet(key, value); [nav popViewControllerAnimated:YES]; } copy] } mutableCopy];
        if ([key isEqualToString:@"appIcon"]) row[@"image"] = IGTAppIconImage(value) ?: [UIImage new];
        if ([key isEqualToString:@"fontSize"]) row[@"font"] = [UIFont systemFontOfSize:17 * value.doubleValue]; // each size drawn at that size
        if ([key isEqualToString:@"appFont"] && value.length) {
            UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{ UIFontDescriptorFamilyAttribute: value }];
            row[@"font"] = [UIFont fontWithDescriptor:d size:17];
        }
        [rows addObject:row];
    }
    return @[ @{ @"items": rows } ];
}

@interface IGTPageController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, copy) IGTPageBlock page;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray<NSDictionary *> *sections; // what's on screen now
@property (nonatomic, copy) NSString *query;                    // main menu search
@end

static char kHeaderTapKey;

@implementation IGTPageController
- (BOOL)isRoot { return self.navigationController.viewControllers.firstObject == self; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = kIGTBackground;
    self.viewRespectsSystemMinimumLayoutMargins = NO;
    UITableView *tv = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.backgroundColor = kIGTBackground;
    tv.separatorColor = IGTPalette(IGTPaletteLine);
    tv.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    tv.sectionHeaderTopPadding = 0;
    tv.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    tv.dataSource = self;
    tv.delegate = self;
    [self.view addSubview:tv];
    self.tableView = tv;
    if (self.isRoot) {
        self.navigationItem.leftBarButtonItem = IGTCircleButton(@"xmark", self, @selector(close));
        self.navigationItem.rightBarButtonItem = IGTCircleButton(@"arrow.clockwise", self, @selector(restartInstagram));
        self.navigationItem.rightBarButtonItem.accessibilityLabel = @"Restart Instagram";
        [self addLogo];
        [self addSearchBar];
    } else {
        self.navigationItem.hidesBackButton = YES;
        self.navigationItem.leftBarButtonItem = IGTCircleButton(@"chevron.left", self, @selector(back));
    }
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
// iOS won't let an app relaunch itself: go to the Home Screen, then quit, so the next tap starts it fresh.
- (void)restartInstagram { IGTAskRestart(@"Close Instagram so your changes apply? Open it again from the Home Screen."); }
- (void)back { [self.navigationController popViewControllerAnimated:YES]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }

// GRx's pill and name; a double tap shows who made it, then fades away.
- (void)addLogo {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 150)];
    UIImageView *pill = [[UIImageView alloc] initWithImage:IGTPillImage()];
    pill.tintColor = kIGTText;
    pill.frame = CGRectMake(0, 14, 64, 64);
    UILabel *name = [UILabel new];
    name.text = @"GRx";
    name.textColor = kIGTText;
    name.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
    [name sizeToFit];
    UILabel *credit = [UILabel new];
    credit.text = [NSString stringWithFormat:@"Version %s", GRX_VERSION];
    credit.textColor = kIGTDim;
    credit.font = [UIFont systemFontOfSize:14];
    credit.textAlignment = NSTextAlignmentCenter;
    credit.frame = CGRectMake(0, 0, 200, 20);
    // The table sets the header's width later, so center with constraints, not frames.
    NSArray<NSNumber *> *centerY = @[@46, @98, @126];
    [@[pill, name, credit] enumerateObjectsUsingBlock:^(UIView *v, NSUInteger i, BOOL *stop) {
        CGSize size = v.bounds.size;
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [header addSubview:v];
        [NSLayoutConstraint activateConstraints:@[
            [v.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
            [v.centerYAnchor constraintEqualToAnchor:header.topAnchor constant:centerY[i].doubleValue],
            [v.widthAnchor constraintEqualToConstant:size.width],
            [v.heightAnchor constraintEqualToConstant:size.height],
        ]];
    }];
    IGTBlockTarget *target = [IGTBlockTarget new];
    __weak UILabel *weakCredit = credit;
    target.block = ^(id g) {
        UILabel *c = weakCredit;
        NSString *version = [NSString stringWithFormat:@"Version %s", GRX_VERSION];
        if (![c.text isEqualToString:version]) return;
        [UIView transitionWithView:c duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{ c.text = @"by Gökay"; } completion:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView transitionWithView:c duration:0.4 options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ c.text = version; } completion:nil];
        });
    };
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(fire:)];
    tap.numberOfTapsRequired = 2;
    [header addGestureRecognizer:tap];
    objc_setAssociatedObject(header, &kHeaderTapKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.tableView.tableHeaderView = header;
}

- (void)addSearchBar {
    UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:IGTSettingsIsLight() ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark]];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.layer.cornerRadius = 26;
    bar.layer.borderWidth = 1;
    bar.layer.borderColor = [kIGTText colorWithAlphaComponent:0.12].CGColor;
    bar.clipsToBounds = YES;
    UITextField *field = [UITextField new];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.textColor = kIGTText;
    field.font = [UIFont systemFontOfSize:19];
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Search Settings"
        attributes:@{ NSForegroundColorAttributeName: kIGTDim }];
    field.returnKeyType = UIReturnKeySearch;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.delegate = self;
    UIImageView *glass = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium]]];
    glass.tintColor = kIGTText;
    glass.contentMode = UIViewContentModeLeft;
    glass.frame = CGRectMake(0, 0, 36, 24);
    field.leftView = glass;
    field.leftViewMode = UITextFieldViewModeAlways;
    [field addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    [bar.contentView addSubview:field];
    [self.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [bar.heightAnchor constraintEqualToConstant:52],
        [field.leadingAnchor constraintEqualToAnchor:bar.contentView.leadingAnchor constant:16],
        [field.trailingAnchor constraintEqualToAnchor:bar.contentView.trailingAnchor constant:-12],
        [field.topAnchor constraintEqualToAnchor:bar.contentView.topAnchor],
        [field.bottomAnchor constraintEqualToAnchor:bar.contentView.bottomAnchor],
    ]];
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 76, 0);
}
- (void)searchChanged:(UITextField *)field { self.query = field.text; [self reload]; }
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }

// Rows matching the search on every page, grouped under the page they're on.
- (NSArray *)searchResults {
    NSString *q = [self.query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSMutableArray *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray *> *byPage = [NSMutableDictionary dictionary];
    NSMutableSet *seen = [NSMutableSet set];
    IGTWalk(IGTRootPage(), @"", 0, ^(NSDictionary *item, NSString *page) {
        NSString *text = [NSString stringWithFormat:@"%@ %@", item[@"title"] ?: @"", item[@"subtitle"] ?: @""];
        NSString *id_ = [NSString stringWithFormat:@"%@/%@", item[@"key"] ?: page, item[@"title"]];
        if (item[@"info"] || ![text localizedCaseInsensitiveContainsString:q] || [seen containsObject:id_]) return;
        [seen addObject:id_];
        if (!byPage[page]) { byPage[page] = [NSMutableArray array]; [order addObject:page]; }
        [byPage[page] addObject:item];
    });
    NSMutableArray *sections = [NSMutableArray array];
    for (NSString *page in order) [sections addObject:@{ @"title": page, @"items": byPage[page] }];
    if (!sections.count) [sections addObject:@{ @"footer": @"No settings match.", @"items": @[] }];
    return sections;
}

- (void)reload {
    NSMutableArray *visible = [NSMutableArray array];
    NSArray *source = self.query.length ? [self searchResults] : self.page();
    for (NSDictionary *section in source) {
        NSMutableDictionary *s = [section mutableCopy];
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *item in section[@"items"])
            if (!item[@"page"] || [((IGTPageBlock)item[@"page"])() count]) [items addObject:item];
        s[@"items"] = items;
        if (items.count || s[@"footer"]) [visible addObject:s];
    }
    self.sections = visible;
    [self.tableView reloadData];
}

- (NSDictionary *)itemAt:(NSIndexPath *)ip { return self.sections[ip.section][@"items"][ip.row]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [self.sections[s][@"items"] count]; }

- (UIView *)sectionView:(NSString *)text header:(BOOL)header {
    if (!text.length) return nil;
    UIView *v = [UIView new];
    UILabel *l = IGTSectionLabel(text, header);
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [v addSubview:l];
    [NSLayoutConstraint activateConstraints:@[
        [l.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:38],
        [l.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-38],
        [l.topAnchor constraintEqualToAnchor:v.topAnchor constant:header ? 22 : 8],
        [l.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:header ? -10 : -4],
    ]];
    return v;
}
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s { return [self sectionView:self.sections[s][@"title"] header:YES]; }
- (UIView *)tableView:(UITableView *)tv viewForFooterInSection:(NSInteger)s { return [self sectionView:self.sections[s][@"footer"] header:NO]; }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s {
    return [self.sections[s][@"title"] length] ? UITableViewAutomaticDimension : 20;
}
- (CGFloat)tableView:(UITableView *)tv heightForFooterInSection:(NSInteger)s {
    return [self.sections[s][@"footer"] length] ? UITableViewAutomaticDimension : 12;
}
- (CGFloat)tableView:(UITableView *)tv estimatedHeightForHeaderInSection:(NSInteger)s { return 50; }
- (CGFloat)tableView:(UITableView *)tv estimatedHeightForFooterInSection:(NSInteger)s { return 30; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = [self itemAt:ip];
    if (item[@"view"]) { // a whole custom view, no card
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.backgroundColor = UIColor.clearColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UIView *v = ((IGTViewBlock)item[@"view"])(self.navigationController);
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:v];
        [NSLayoutConstraint activateConstraints:@[
            [v.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor],
            [v.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor],
            [v.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor],
            [v.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
        ]];
        return cell;
    }
    NSString *key = item[@"key"];
    BOOL info = item[@"info"] != nil;
    IGTCell *cell = [[IGTCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = kIGTCard;
    cell.tintColor = kIGTText;

    UIListContentConfiguration *c = UIListContentConfiguration.subtitleCellConfiguration;
    c.attributedText = IGTRowTitle(info ? @"How It Works" : item[@"title"], item[@"badge"],
                                   info ? kIGTDim : kIGTText, item[@"font"] ?: [UIFont systemFontOfSize:17]);
    c.secondaryText = item[@"subtitle"];
    c.secondaryTextProperties.font = [UIFont systemFontOfSize:13];
    c.secondaryTextProperties.color = kIGTDim;
    c.textToSecondaryTextVerticalPadding = 3;
    c.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(13, 18, 13, 8);
    NSString *icon = info ? @"info.circle" : item[@"icon"];
    if (icon) {
        c.image = IGTIconTile(icon, info ? kIGTDim : kIGTText);
        c.imageProperties.reservedLayoutSize = CGSizeMake(32, 32);
        c.imageToTextPadding = 16;
    } else if (item[@"image"]) {
        c.image = item[@"image"];
        c.imageProperties.maximumSize = CGSizeMake(40, 40);
        c.imageProperties.cornerRadius = 9;
    }
    cell.contentConfiguration = c;

    if (item[@"check"]) {
        cell.accessoryType = [item[@"check"] boolValue] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else if (item[@"choices"]) {
        NSString *label, *current = IGTString(key);
        for (NSArray *row in ((IGTChoices)item[@"choices"])()) if ([row[0] isEqualToString:current]) label = row[1];
        cell.accessoryView = IGTChevron(label);
    } else if (item[@"page"] || item[@"action"] || info) {
        cell.accessoryView = IGTChevron(item[@"detail"] ? ((IGTDetailBlock)item[@"detail"])() : nil);
    } else if (item[@"slider"]) {
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 140, 32)];
        slider.minimumValue = [item[@"slider"][0] floatValue];
        slider.maximumValue = [item[@"slider"][1] floatValue];
        slider.value = IGTNumber(key);
        slider.minimumTrackTintColor = IGTPalette(IGTPaletteOn);
        __weak UISlider *weakSlider = slider;
        [slider addAction:[UIAction actionWithHandler:^(UIAction *a) { IGTSet(key, @(weakSlider.value)); }]
            forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = slider;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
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
    } else if (key) {
        UISwitch *sw = [UISwitch new];
        sw.on = IGTFlag(key);
        sw.onTintColor = IGTPalette(IGTPaletteOn);
        sw.thumbTintColor = IGTPalette(IGTPaletteThumb);
        sw.backgroundColor = IGTPalette(IGTPaletteOffTrack); // the off track
        sw.layer.cornerRadius = sw.bounds.size.height / 2;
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
    UINavigationController *nav = self.navigationController;
    if (item[@"action"]) {
        ((IGTActionBlock)item[@"action"])(nav);
        if (item[@"check"]) return;
        [self reload];
    } else if (item[@"page"]) {
        [nav pushViewController:IGTPageViewController(item[@"title"], item[@"page"]) animated:YES];
    } else if (item[@"choices"]) {
        [nav pushViewController:IGTPageViewController(item[@"title"], ^{ return IGTChoicePage(item); }) animated:YES];
    } else if (item[@"info"]) {
        NSString *text = item[@"info"];
        [nav pushViewController:IGTPageViewController(@"How It Works", ^{ return @[ @{ @"footer": text, @"items": @[] } ]; }) animated:YES];
    }
}
@end

UIViewController *IGTPageViewController(NSString *title, IGTPageBlock page) {
    IGTPageController *vc = [IGTPageController new];
    vc.title = title;
    vc.page = page;
    return vc;
}

// Dark, flat bar with a centered bold title; swipe-back still works with our custom back button.
@interface IGTSettingsNav : UINavigationController <UIGestureRecognizerDelegate>
@end
@implementation IGTSettingsNav
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = IGTSettingsIsLight() ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    UINavigationBarAppearance *a = [UINavigationBarAppearance new];
    [a configureWithOpaqueBackground];
    a.backgroundColor = kIGTBackground;
    a.shadowColor = nil;
    a.titleTextAttributes = @{ NSForegroundColorAttributeName: kIGTText,
                               NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightBold] };
    self.navigationBar.standardAppearance = a;
    self.navigationBar.scrollEdgeAppearance = a;
    self.navigationBar.compactAppearance = a;
    self.interactivePopGestureRecognizer.delegate = self;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g { return self.viewControllers.count > 1; }
@end

void IGTOpenSettings(void) {
    if ([IGTTopViewController() isKindOfClass:IGTSettingsNav.class]) return;
    IGTUnlockSettings(^{
        UIViewController *top = IGTTopViewController();
        if (!top || [top isKindOfClass:IGTSettingsNav.class]) return;
        UIViewController *root = IGTPageViewController(@"GRx", ^{ return IGTRootPage(); });
        [top presentViewController:[[IGTSettingsNav alloc] initWithRootViewController:root] animated:YES completion:nil];
    });
}

#pragma mark - Startup

static char kWindowGestureKey;

// Proof that GRx loaded, and a way into settings that needs no Instagram hook: tap the banner.
static void IGTShowLaunchBanner(UIWindow *window) {
    UILabel *banner = [UILabel new];
    banner.text = [NSString stringWithFormat:@"GRx %@ · %d hooks on, %d skipped · Tap for settings (or GRx on your profile)",
                   @GRX_VERSION, gIGTHooksOn, gIGTHooksSkipped];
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

// Priority 102: after Migrate (101), before every other constructor, so they read registered defaults (e.g. Pure Black).
__attribute__((constructor(102))) static void IGTSettingsInit(void) {
    if (IGTIsExtension()) { IGTLog(@"loaded, GRx %s", GRX_VERSION); return; }
    NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
    IGTWalk(IGTRootPage(), nil, 0, ^(NSDictionary *item, NSString *page) {
        if (item[@"default"]) defaults[IGTKey(item[@"key"])] = item[@"default"];
    });
    defaults[IGTKey(@"themes")] = defaults[IGTKey(@"currentTheme")] = @""; // lets restore accept the saved themes
    defaults[IGTKey(@"appFontSource")] = @""; // Fonts.mm: the App font's catalog name, restored with it
    [NSUserDefaults.standardUserDefaults registerDefaults:defaults];
    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) { IGTSetUpWindow(n.object); }];
    IGTLog(@"loaded, GRx %s, Instagram %@", GRX_VERSION, NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]);
}
