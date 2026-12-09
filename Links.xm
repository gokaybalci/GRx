// Shortcuts & Links: instagram://grx links open an GRx page or switch a setting, for the Shortcuts app.
//   instagram://grx                      GRx settings
//   instagram://grx/<page>               a page, e.g. instagram://grx/privacy
//   instagram://grx/set/<key>/<on|off|toggle>
// Instagram has no "grx" route, so we take those URLs before its scene delegate sees them.
#import "IGT.h"

typedef NSArray<NSDictionary *> *(*IGTPageFn)(void);
static const struct { const char *slug, *title; IGTPageFn page; } kPages[] = {
    {"privacy", "Privacy", IGTPrivacyPage}, {"downloads", "Downloads", IGTDownloadsPage}, {"ads", "Ads & Clutter", IGTAdsPage},
    {"filters", "Filters", IGTFiltersPage}, {"confirmations", "Confirmations", IGTConfirmationsPage}, {"feed", "Feed", IGTFeedPage},
    {"reels", "Reels", IGTReelsPage}, {"stories", "Stories", IGTStoriesPage}, {"messages", "Messages", IGTMessagesPage},
    {"profiles", "Profiles", IGTProfilesPage}, {"analyzer", "Profile Analyzer", IGTProfileAnalyzerPage},
    {"archive", "Stories Archive", IGTStoriesArchivePage}, {"interface", "Interface", IGTInterfacePage},
    {"themes", "Themes", IGTThemesPage}, {"general", "General", IGTGeneralPage}, {"grx", "GRx", IGTAboutPage},
};
static const int kPageCount = sizeof(kPages) / sizeof(kPages[0]);

static BOOL IGTIsBoolSetting(NSString *key) {
    id def = [[NSUserDefaults.standardUserDefaults volatileDomainForName:NSRegistrationDomain] objectForKey:[@"grx." stringByAppendingString:key]];
    return [def isKindOfClass:NSNumber.class];
}

static void IGTOpenPage(NSString *slug) {
    IGTUnlockSettings(^{
        IGTOpenSettings(); // already unlocked, so this presents right away
        UIViewController *top = IGTTopViewController();
        if (![top isKindOfClass:NSClassFromString(@"IGTSettingsNav")]) return;
        for (int i = 0; i < kPageCount; i++) if ([slug isEqualToString:@(kPages[i].slug)]) {
            IGTPageFn fn = kPages[i].page;
            [(UINavigationController *)top pushViewController:IGTPageViewController(@(kPages[i].title), ^{ return fn(); }) animated:NO];
        }
    });
}

// YES when the URL is ours (handled or not), so Instagram never sees it.
static BOOL IGTHandleLink(NSURL *url) {
    if (![url.scheme.lowercaseString isEqualToString:@"instagram"] || ![url.host.lowercaseString isEqualToString:@"grx"]) return NO;
    NSMutableArray<NSString *> *parts = [url.pathComponents mutableCopy];
    [parts removeObject:@"/"];
    IGTLog(@"link %@", url.absoluteString);
    if (parts.count == 3 && [parts[0] isEqualToString:@"set"]) {
        NSString *key = parts[1], *value = parts[2].lowercaseString;
        if (!IGTIsBoolSetting(key)) { IGTToast([NSString stringWithFormat:@"GRx has no switch called %@", key]); return YES; }
        BOOL on = [value isEqualToString:@"toggle"] ? !IGTFlag(key) : [value isEqualToString:@"on"];
        if (![value isEqualToString:@"toggle"] && ![value isEqualToString:@"on"] && ![value isEqualToString:@"off"]) {
            IGTToast(@"Use on, off or toggle"); return YES;
        }
        // Any app or web page can open this link: never change a switch without Settings Lock and a yes.
        IGTUnlockSettings(^{
            IGTConfirm([NSString stringWithFormat:@"Turn %@ %@?", key, on ? @"on" : @"off"], @"Turn it", ^{
                IGTSet(key, @(on));
                IGTToast([NSString stringWithFormat:@"%@ %@", key, on ? @"on" : @"off"]);
            });
        });
    } else {
        IGTOpenPage(parts.firstObject.lowercaseString);
    }
    return YES;
}

// Scene URLs minus ours; handles ours. Called before Instagram's own handler.
static NSSet *IGTTakeLinks(NSSet<UIOpenURLContext *> *contexts) {
    NSMutableSet *rest = [NSMutableSet set];
    for (UIOpenURLContext *c in contexts) if (!IGTHandleLink(c.URL)) [rest addObject:c];
    return rest;
}

// At a cold launch the link comes with the scene; wait for Instagram's first screen like the launch banner does.
static void IGTLaunchLinks(UISceneConnectionOptions *options) {
    for (UIOpenURLContext *c in options.URLContexts) {
        NSURL *url = c.URL;
        if ([url.host.lowercaseString isEqualToString:@"grx"])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ IGTHandleLink(url); });
    }
}

// Instagram 458 has two scene delegates (a Meta shim and IGSceneDelegate); hook whichever exist.
%group ShimLinks
%hook IGTShimDelegate
- (void)scene:(UIScene *)scene openURLContexts:(NSSet *)contexts {
    NSSet *rest = IGTTakeLinks(contexts);
    if (rest.count) %orig(scene, rest);
}
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    IGTLaunchLinks(options);
    %orig;
}
%end
%end

%group SwiftLinks
%hook IGTSwiftSceneDelegate
- (void)scene:(UIScene *)scene openURLContexts:(NSSet *)contexts {
    NSSet *rest = IGTTakeLinks(contexts);
    if (rest.count) %orig(scene, rest);
}
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    IGTLaunchLinks(options);
    %orig;
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class shim = objc_getClass("METASceneDelegateShim");
    if (IGTCanHook(shim, @selector(scene:openURLContexts:), @"shortcut links")
        && IGTCanHook(shim, @selector(scene:willConnectToSession:options:), @"shortcut links"))
        %init(ShimLinks, IGTShimDelegate = shim);
    Class swift = objc_getClass("_TtC19IGSceneDelegateCore15IGSceneDelegate");
    if (IGTCanHook(swift, @selector(scene:openURLContexts:), @"shortcut links")
        && IGTCanHook(swift, @selector(scene:willConnectToSession:options:), @"shortcut links"))
        %init(SwiftLinks, IGTSwiftSceneDelegate = swift);
}

#pragma mark - Page

static NSDictionary *IGTCopyRow(NSString *title, NSString *subtitle, NSString *link) {
    return @{ @"title": title, @"subtitle": subtitle ?: link, @"icon": @"link", @"action": [^(UINavigationController *nav) {
        UIPasteboard.generalPasteboard.string = link;
        IGTToast(@"Link copied");
    } copy] };
}

// Every switch on a page and its sub-pages (depth-limited: "See Also" rows link pages in cycles).
static void IGTCollectSwitches(NSArray<NSDictionary *> *sections, int depth, NSMutableSet *seen, NSMutableArray *rows) {
    for (NSDictionary *section in sections)
        for (NSDictionary *item in section[@"items"]) {
            NSString *key = item[@"key"];
            if (key && [item[@"default"] isKindOfClass:NSNumber.class] && !item[@"choices"] && ![seen containsObject:key]) {
                [seen addObject:key];
                NSString *link = [NSString stringWithFormat:@"instagram://grx/set/%@/toggle", key];
                [rows addObject:IGTCopyRow(item[@"title"] ?: key, link, link)];
            }
            if (item[@"page"] && depth < 2) IGTCollectSwitches(((IGTPageBlock)item[@"page"])(), depth + 1, seen, rows);
        }
}

static NSArray<NSDictionary *> *IGTSettingLinksPage(void) {
    static BOOL busy; // the GRx page links back here through Shortcuts & Links
    if (busy) return @[];
    busy = YES;
    NSMutableArray *sections = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (int i = 0; i < kPageCount; i++) {
        NSMutableArray *rows = [NSMutableArray array];
        IGTCollectSwitches(kPages[i].page(), 0, seen, rows);
        if (rows.count) [sections addObject:@{ @"title": @(kPages[i].title), @"items": rows }];
    }
    busy = NO;
    return sections;
}

NSArray<NSDictionary *> *IGTShortcutsPage(void) {
    NSMutableArray *pages = [NSMutableArray arrayWithObject:IGTCopyRow(@"GRx Settings", nil, @"instagram://grx")];
    for (int i = 0; i < kPageCount; i++)
        [pages addObject:IGTCopyRow(@(kPages[i].title), nil, [NSString stringWithFormat:@"instagram://grx/%s", kPages[i].slug])];
    return @[
        @{ @"footer": @"Tap a link to copy it. In Shortcuts, use the Open URLs action with it.", @"items": @[
            @{ @"title": @"Turn a Setting On or Off", @"subtitle": @"instagram://grx/set/<setting>/on, off or toggle", @"icon": @"switch.2",
               @"page": [^{ return IGTSettingLinksPage(); } copy] },
        ] },
        @{ @"title": @"Open a Page", @"items": pages },
    ];
}
