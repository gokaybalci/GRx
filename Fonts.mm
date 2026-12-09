// Fonts page: GRx's own fonts (grx-repo's server) and the Google Fonts catalog, by category. A tapped family
// downloads into Library/GRx-Fonts; downloaded families are registered with CoreText at launch so App font can use them.
#import "IGT.h"
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSMutableDictionary<NSString *, NSString *> *gDownloaded; // Google family → family name CoreText registered

static NSURL *IGTLibraryURL(NSString *name) {
    NSURL *lib = [NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    return [lib URLByAppendingPathComponent:name];
}

// Registers one family's files; returns the family name CoreText reports (can differ from Google's, e.g. "Inter 18pt").
static NSString *IGTRegisterFontDir(NSURL *dir) {
    NSString *family;
    for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil]) {
        CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file, kCTFontManagerScopeProcess, NULL); // fails harmlessly if already registered
        NSArray *descs = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)file));
        if (!family && descs.count)
            family = CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)descs[0], kCTFontFamilyNameAttribute));
    }
    return family;
}

void IGTRegisterDownloadedFonts(void) {
    gDownloaded = [NSMutableDictionary dictionary];
    NSURL *root = IGTLibraryURL(@"GRx-Fonts");
    for (NSURL *dir in [NSFileManager.defaultManager contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:nil]) {
        NSString *family = IGTRegisterFontDir(dir);
        if (family) gDownloaded[dir.lastPathComponent] = family;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // appFontSource: the App font's catalog name, so a restore on another install can download it again
        // (CoreText's name can differ, e.g. "Inter 18pt" for "Inter").
        [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *n) {
            if (![n.object isEqual:@"appFont"]) return;
            NSString *font = IGTString(@"appFont");
            NSString *source = [gDownloaded allKeysForObject:font].firstObject;
            if (source) IGTSet(@"appFontSource", source);
            else if (!font.length || [UIFont fontNamesForFamilyName:font].count) IGTSet(@"appFontSource", @""); // system or imported
            // else: a restored name whose files aren't here yet; keep the restored source
        }];
        // Fonts downloaded before 0.9.17 have no source yet; quietly fill it in (saved with the next sync).
        NSString *source = [gDownloaded allKeysForObject:IGTString(@"appFont")].firstObject;
        if (source && !IGTString(@"appFontSource").length) [NSUserDefaults.standardUserDefaults setObject:source forKey:@"grx.appFontSource"];
    });
}

// Google's JSON endpoints may start with an anti-XSSI ")]}'" line.
static id IGTParseGoogleJSON(NSData *data) {
    NSUInteger start = [data rangeOfData:[@"{" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, MIN(data.length, 16))].location;
    if (start == NSNotFound) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:[data subdataWithRange:NSMakeRange(start, data.length - start)] options:0 error:nil];
    return [json isKindOfClass:NSDictionary.class] ? json : nil;
}

// Static weights beat variable files (weight matching needs real instances). Among static width or
// optical-size sets (Roboto_Condensed-…, Inter_24pt-…) keep the plainest: the shortest name prefix.
static NSArray<NSDictionary *> *IGTPickFontFiles(NSArray<NSDictionary *> *refs) {
    NSMutableArray *fonts = [NSMutableArray array], *statics = [NSMutableArray array];
    for (NSDictionary *r in refs) {
        if (![r isKindOfClass:NSDictionary.class] || ![r[@"filename"] isKindOfClass:NSString.class] || ![r[@"url"] isKindOfClass:NSString.class]) continue;
        NSString *name = r[@"filename"];
        if (![@[@"ttf", @"otf"] containsObject:name.pathExtension.lowercaseString]) continue;
        [([name hasPrefix:@"static/"] ? statics : fonts) addObject:r];
    }
    if (!statics.count) return fonts;
    NSString *(^prefix)(NSDictionary *) = ^(NSDictionary *r) {
        return [[r[@"filename"] lastPathComponent] componentsSeparatedByString:@"-"].firstObject;
    };
    NSString *best;
    for (NSDictionary *r in statics) {
        NSString *p = prefix(r);
        if (!best || p.length < best.length || (p.length == best.length && [p compare:best] < 0)) best = p;
    }
    return [statics filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *r, id b) {
        return [prefix(r) isEqualToString:best];
    }]];
}

// GRx's own font server (grx-repo), with its token; set at build time. Empty: Google Fonts only.
// https only: the token is in the path. Failures are logged by code, never with the NSError (its text holds the URL).
static NSString *IGTFontServer(void) {
    NSString *s = [@GRX_FONT_SERVER stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    return [s hasPrefix:@"https://"] ? s : @"";
}
static NSString *IGTErrText(NSError *e) { return e ? [NSString stringWithFormat:@"%@ %ld", e.domain, (long)e.code] : @"no error"; }

// Downloads every file into a temp folder and moves it into place only if all arrived.
// refs: @[{filename, url}]; `finish` runs on the main queue with the registered family, or nil.
static void IGTDownloadFiles(NSString *family, NSArray<NSDictionary *> *refs, void (^finish)(NSString *registered)) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [fm createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];
    dispatch_group_t group = dispatch_group_create();
    __block BOOL failed = NO; // only written from NSURLSession's serial delegate queue
    for (NSDictionary *r in refs) {
        dispatch_group_enter(group);
        [[NSURLSession.sharedSession downloadTaskWithURL:[NSURL URLWithString:r[@"url"]] completionHandler:^(NSURL *tmp, NSURLResponse *fr, NSError *ferr) {
            NSURL *dest = [tmpDir URLByAppendingPathComponent:[r[@"filename"] lastPathComponent]];
            BOOL ok = tmp && [(NSHTTPURLResponse *)fr statusCode] == 200; // an error page is not a font
            if (!ok || ![fm moveItemAtURL:tmp toURL:dest error:&ferr]) { IGTLog(@"font file failed: %@ %@", r[@"filename"], IGTErrText(ferr)); failed = YES; }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *root = IGTLibraryURL(@"GRx-Fonts"), *dir = [root URLByAppendingPathComponent:family];
        [fm createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil];
        if (!failed) [fm removeItemAtURL:dir error:nil]; // keep an installed copy if this download failed
        BOOL moved = !failed && [fm moveItemAtURL:tmpDir toURL:dir error:nil];
        if (!moved) [fm removeItemAtURL:tmpDir error:nil];
        NSString *registered = moved ? IGTRegisterFontDir(dir) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ finish(registered); });
    });
}

// row: a catalog row. Server rows carry their file paths; Google ones need the family's file list first.
static void IGTDownloadFamily(NSDictionary *row, void (^done)(NSString *registered)) {
    NSString *family = row[@"family"];
    void (^fail)(void) = ^{ dispatch_async(dispatch_get_main_queue(), ^{ done(nil); }); };
    if (!family.length || [family containsString:@"/"] || [family hasPrefix:@"."]) { fail(); return; } // it names a folder
    if (row[@"files"]) {
        NSMutableArray *refs = [NSMutableArray array];
        for (NSString *path in row[@"files"]) {
            NSString *escaped = [path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
            [refs addObject:@{ @"filename": path, @"url": [NSString stringWithFormat:@"%@/fonts/%@", IGTFontServer(), escaped] }];
        }
        IGTDownloadFiles(family, refs, done);
        return;
    }
    NSString *q = [family stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *list = [NSURL URLWithString:[@"https://fonts.google.com/download/list?family=" stringByAppendingString:q]];
    [[NSURLSession.sharedSession dataTaskWithURL:list completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *manifest = data ? IGTParseGoogleJSON(data)[@"manifest"] : nil;
        NSArray *refs = [manifest isKindOfClass:NSDictionary.class] && [manifest[@"fileRefs"] isKindOfClass:NSArray.class]
            ? IGTPickFontFiles(manifest[@"fileRefs"]) : @[];
        if (!refs.count) { IGTLog(@"font list failed for %@: %@", family, IGTErrText(err)); fail(); return; }
        IGTDownloadFiles(family, refs, done);
    }] resume];
}

// After a restore on a new install: the App font setting came back but its files didn't, so download them again.
// Imported files can't come back.
void IGTDownloadMissingAppFont(void) {
    NSString *current = IGTString(@"appFont");
    if (!current.length || [gDownloaded.allValues containsObject:current]) return;
    NSString *font = IGTString(@"appFontSource").length ? IGTString(@"appFontSource") : current; // older saves have no source
    void (^download)(NSDictionary *) = ^(NSDictionary *row) {
        IGTDownloadFamily(row, ^(NSString *registered) {
            if (!registered) { IGTLog(@"app font %@: download failed", font); return; }
            IGTLog(@"app font %@: downloaded as %@", font, registered);
            gDownloaded[row[@"family"]] = registered;
            IGTSet(@"appFont", registered);
            IGTToast([NSString stringWithFormat:@"Downloaded %@. Restart Instagram to apply", registered]);
        });
    };
    if (!IGTFontServer().length) { download(@{ @"family": font }); return; }
    [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:[IGTFontServer() stringByAppendingString:@"/fonts.json"]]
                               completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
        NSArray *list = data ? IGTParseGoogleJSON(data)[@"families"] : nil;
        NSDictionary *row = @{ @"family": font }; // not ours: Google
        for (NSDictionary *f in [list isKindOfClass:NSArray.class] ? list : @[])
            if ([f isKindOfClass:NSDictionary.class] && [f[@"family"] isEqual:font] && [f[@"files"] isKindOfClass:NSArray.class])
                row = @{ @"family": font, @"files": f[@"files"] };
        download(row);
    }] resume];
}

#pragma mark - Browser

@interface IGTGoogleFontsController : UITableViewController <UISearchResultsUpdating>
@property (nonatomic, copy) NSArray<NSDictionary *> *catalog; // server rows {family, category, files} first, then Google's {family, category}
@property (nonatomic, copy) NSArray<NSDictionary *> *serverRows, *googleRows;
@property (nonatomic, copy) NSArray<NSDictionary *> *shown;
@property (nonatomic, strong) UISegmentedControl *categories;
@property (nonatomic, strong) UISearchController *search;
@property (nonatomic, copy) NSString *downloading;
@property (nonatomic, strong) NSCache<NSString *, UIFont *> *previews; // family → its name drawn in itself
@property (nonatomic, strong) NSMutableSet<NSString *> *previewing;   // fetching or failed: don't ask again
@end

@implementation IGTGoogleFontsController
static NSArray<NSArray<NSString *> *> *IGTFontCategories(void) { // Google category, segment label
    return @[@[@"Sans Serif", @"Sans"], @[@"Serif", @"Serif"], @[@"Display", @"Display"], @[@"Handwriting", @"Hand"], @[@"Monospace", @"Mono"]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Fonts";
    self.tableView.backgroundColor = UIColor.blackColor;
    NSMutableArray *labels = [NSMutableArray array];
    for (NSArray *c in IGTFontCategories()) [labels addObject:c[1]];
    self.categories = [[UISegmentedControl alloc] initWithItems:labels];
    self.categories.selectedSegmentIndex = 0;
    [self.categories addTarget:self action:@selector(refilter) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = self.categories;
    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.searchResultsUpdater = self;
    self.search.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = self.search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    [self loadCatalog];
}

// GRx's server list is small and always fetched; Google's catalog is ~3 MB, so it is cached for a week in Caches.
- (void)loadCatalog {
    if (IGTFontServer().length)
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:[IGTFontServer() stringByAppendingString:@"/fonts.json"]]
                                   completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
            NSArray *list = data ? IGTParseGoogleJSON(data)[@"families"] : nil;
            NSMutableArray *rows = [NSMutableArray array];
            for (NSDictionary *f in [list isKindOfClass:NSArray.class] ? list : @[])
                if ([f isKindOfClass:NSDictionary.class] && [f[@"family"] isKindOfClass:NSString.class]
                    && [f[@"category"] isKindOfClass:NSString.class] && [f[@"files"] isKindOfClass:NSArray.class])
                    [rows addObject:@{ @"family": f[@"family"], @"category": f[@"category"], @"files": f[@"files"] }];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!rows.count) IGTLog(@"font server list failed: %@", IGTErrText(err));
                self.serverRows = rows;
                [self mergeCatalogs];
            });
        }] resume];
    NSURL *cache = [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject
                    URLByAppendingPathComponent:@"GRx-google-fonts.json"];
    NSDate *modified = [NSFileManager.defaultManager attributesOfItemAtPath:cache.path error:nil].fileModificationDate;
    NSData *cached = modified && -modified.timeIntervalSinceNow < 7 * 86400 ? [NSData dataWithContentsOfURL:cache] : nil;
    if (cached && [self useCatalog:cached]) return;
    [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:@"https://fonts.google.com/metadata/fonts"]
                               completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (data && [self useCatalog:data]) [data writeToURL:cache atomically:YES];
            else IGTToast(@"Couldn't load Google Fonts");
        });
    }] resume];
}

- (BOOL)useCatalog:(NSData *)data {
    NSArray *list = IGTParseGoogleJSON(data)[@"familyMetadataList"];
    if (![list isKindOfClass:NSArray.class]) return NO;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *f in list)
        if ([f isKindOfClass:NSDictionary.class] && [f[@"family"] isKindOfClass:NSString.class] && [f[@"category"] isKindOfClass:NSString.class])
            [rows addObject:@{ @"family": f[@"family"], @"category": f[@"category"],
                               @"popularity": [f[@"popularity"] isKindOfClass:NSNumber.class] ? f[@"popularity"] : @(INT_MAX) }];
    [rows sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"popularity" ascending:YES]]]; // 1 = most popular
    self.googleRows = rows;
    [self mergeCatalogs];
    return rows.count > 0;
}

- (void)mergeCatalogs {
    NSSet *ours = [NSSet setWithArray:[self.serverRows valueForKey:@"family"] ?: @[]];
    NSMutableArray *rows = [NSMutableArray arrayWithArray:self.serverRows ?: @[]];
    for (NSDictionary *f in self.googleRows) if (![ours containsObject:f[@"family"]]) [rows addObject:f];
    self.catalog = rows;
    [self refilter];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)sc { [self refilter]; }

- (void)refilter {
    NSString *category = IGTFontCategories()[self.categories.selectedSegmentIndex][0];
    NSString *text = self.search.searchBar.text;
    self.shown = [self.catalog filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *f, id b) {
        return [f[@"category"] isEqualToString:category] && (!text.length || [f[@"family"] localizedCaseInsensitiveContainsString:text]);
    }]];
    [self.tableView reloadData];
}

// Font file for a preview. Google: a subset with only the letters of the name (a few KB) from its CSS API,
// which serves TrueType to non-browser clients. Server: the family's Regular file (or its first).
- (void)previewURLFor:(NSDictionary *)row done:(void (^)(NSURL *url))done {
    NSString *family = row[@"family"];
    if (row[@"files"]) {
        NSArray *files = row[@"files"];
        NSUInteger i = [files indexOfObjectPassingTest:^BOOL(NSString *f, NSUInteger idx, BOOL *stop) {
            return [f isKindOfClass:NSString.class] && [f.lastPathComponent containsString:@"Regular"];
        }];
        NSString *path = i != NSNotFound ? files[i] : files.firstObject;
        if (![path isKindOfClass:NSString.class]) { done(nil); return; }
        NSString *escaped = [path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
        done([NSURL URLWithString:[NSString stringWithFormat:@"%@/fonts/%@", IGTFontServer(), escaped]]);
        return;
    }
    NSURLComponents *css = [NSURLComponents componentsWithString:@"https://fonts.googleapis.com/css"];
    css.queryItems = @[[NSURLQueryItem queryItemWithName:@"family" value:family], [NSURLQueryItem queryItemWithName:@"text" value:family]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:css.URL];
    [req setValue:@"GRx" forHTTPHeaderField:@"User-Agent"]; // not a browser: TrueType instead of WOFF2
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSRange start = [text rangeOfString:@"url("];
        NSRange end = start.location == NSNotFound ? start : [text rangeOfString:@")" options:0 range:NSMakeRange(NSMaxRange(start), text.length - NSMaxRange(start))];
        done(end.location == NSNotFound ? nil : [NSURL URLWithString:[text substringWithRange:NSMakeRange(NSMaxRange(start), end.location - NSMaxRange(start))]]);
    }] resume];
}

// shortcut: previews are kept in memory only, so reopening the browser fetches them again (a few KB each).
- (UIFont *)previewFor:(NSDictionary *)row {
    NSString *family = row[@"family"];
    UIFont *font = [self.previews objectForKey:family];
    if (font || [self.previewing containsObject:family]) return font;
    if (!self.previews) { self.previews = [NSCache new]; self.previewing = [NSMutableSet set]; }
    [self.previewing addObject:family];
    __weak typeof(self) weakSelf = self;
    [self previewURLFor:row done:^(NSURL *url) {
        if (!url) return;
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
            CTFontDescriptorRef desc = [(NSHTTPURLResponse *)r statusCode] == 200 && data
                ? CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data) : NULL;
            if (!desc) return; // stays in `previewing`: the name keeps the system font
            UIFont *made = (__bridge_transfer UIFont *)CTFontCreateWithFontDescriptor(desc, 17, NULL);
            CFRelease(desc);
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.previews setObject:made forKey:family];
                for (NSIndexPath *ip in weakSelf.tableView.indexPathsForVisibleRows)
                    if ([weakSelf.shown[ip.row][@"family"] isEqualToString:family])
                        [weakSelf.tableView reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
            });
        }] resume];
    }];
    return nil;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return self.shown.count; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    return self.catalog ? @"Tap a font to download it and use it as the app font. Restart Instagram to apply." : @"Loading…";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"font"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"font"];
    NSDictionary *row = self.shown[ip.row];
    NSString *family = row[@"family"], *registered = gDownloaded[family];
    cell.textLabel.text = family;
    UIFont *font = registered ? [UIFont fontWithDescriptor:[UIFontDescriptor fontDescriptorWithFontAttributes:@{ UIFontDescriptorFamilyAttribute: registered }] size:17] : nil;
    cell.textLabel.font = font ?: [self previewFor:row] ?: [UIFont systemFontOfSize:17];
    cell.detailTextLabel.text = [family isEqualToString:self.downloading] ? @"Downloading…" : registered ? @"Downloaded" : row[@"files"] ? @"GRx" : nil;
    cell.accessoryType = registered && [registered isEqualToString:IGTString(@"appFont")] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *row = self.shown[ip.row];
    NSString *family = row[@"family"];
    if (gDownloaded[family]) { [self useFamily:gDownloaded[family]]; return; }
    if (self.downloading) { IGTToast(@"One download at a time"); return; }
    IGTConfirm([NSString stringWithFormat:@"Download %@?", family], @"Download", ^{
        self.downloading = family;
        [self.tableView reloadData];
        __weak typeof(self) weakSelf = self;
        IGTDownloadFamily(row, ^(NSString *registered) {
            weakSelf.downloading = nil;
            if (!registered) { IGTToast([NSString stringWithFormat:@"Couldn't download %@", family]); [weakSelf.tableView reloadData]; return; }
            gDownloaded[family] = registered;
            [weakSelf useFamily:registered];
        });
    });
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    NSString *family = self.shown[ip.row][@"family"];
    if (!gDownloaded[family]) return nil;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete"
        handler:^(UIContextualAction *a, UIView *v, void (^complete)(BOOL)) {
        NSURL *dir = [IGTLibraryURL(@"GRx-Fonts") URLByAppendingPathComponent:family];
        for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil])
            CTFontManagerUnregisterFontsForURL((__bridge CFURLRef)file, kCTFontManagerScopeProcess, NULL);
        [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
        if ([gDownloaded[family] isEqualToString:IGTString(@"appFont")]) IGTSet(@"appFont", @""); // back to the system font
        [gDownloaded removeObjectForKey:family];
        [tv reloadData];
        complete(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

- (void)useFamily:(NSString *)registered {
    IGTSet(@"appFont", registered);
    [self.tableView reloadData];
    IGTToast([NSString stringWithFormat:@"App font: %@. Restart Instagram to apply", registered]);
}
@end

UIViewController *IGTGoogleFontsViewController(void) {
    return [[IGTGoogleFontsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
}

@interface IGTFilePicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^picked)(NSArray<NSURL *> *urls);
@end
@implementation IGTFilePicker
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls { self.picked(urls); }
@end

void IGTPickFiles(UIViewController *from, NSArray *types, BOOL multiple, void (^picked)(NSArray<NSURL *> *urls)) {
    static char key;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.allowsMultipleSelection = multiple;
    IGTFilePicker *delegate = [IGTFilePicker new];
    delegate.picked = picked;
    picker.delegate = delegate;
    objc_setAssociatedObject(picker, &key, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the picker holds its delegate weakly
    [from presentViewController:picker animated:YES completion:nil];
}

// Each imported file gets its own "Imported-<file>" folder, so it can't clash with a Google family's folder.
void IGTImportFonts(UIViewController *from, void (^done)(void)) {
    IGTPickFiles(from, @[UTTypeFont], YES, ^(NSArray<NSURL *> *urls) {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *last;
        for (NSURL *url in urls) {
            NSString *name = [@"Imported-" stringByAppendingString:url.URLByDeletingPathExtension.lastPathComponent];
            NSURL *dir = [IGTLibraryURL(@"GRx-Fonts") URLByAppendingPathComponent:name];
            [fm removeItemAtURL:dir error:nil];
            [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
            NSString *family = [fm copyItemAtURL:url toURL:[dir URLByAppendingPathComponent:url.lastPathComponent] error:nil] ? IGTRegisterFontDir(dir) : nil;
            if (!family) { [fm removeItemAtURL:dir error:nil]; continue; }
            gDownloaded[name] = family;
            last = family;
        }
        if (!last) { IGTToast(@"That isn't a font GRx can use"); return; }
        IGTSet(@"appFont", last);
        IGTToast([NSString stringWithFormat:@"App font: %@. Restart Instagram to apply", last]);
        if (done) done();
    });
}
