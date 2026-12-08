// The "IGG" page: app icon, your settings, troubleshooting.
#import "../IGT.h"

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
        @{ @"title": @"Your Settings", @"items": @[
            @{ @"title": @"Export Settings to Files", @"icon": @"square.and.arrow.up",
               @"action": [^(UINavigationController *nav) { IGTExportSettings(nav); } copy] },
        ] },
        @{ @"title": @"Troubleshooting",
           @"footer": @"Share Log sends IGG.log (skipped hooks, feed item types) to any app, e.g. AirDrop or Notes.",
           @"items": @[
            @{ @"key": @"launchBanner", @"title": @"Show the IGG Banner at Launch", @"default": @NO },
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
