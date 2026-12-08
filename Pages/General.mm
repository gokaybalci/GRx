// General page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTGeneralPage(void) {
    return @[
        @{ @"items": @[
            @{ @"key": @"openLinksInBrowser", @"title": @"Open Web Links in Safari", @"default": @YES },
            @{ @"key": @"hideBetaNag", @"title": @"Hide the TestFlight Update Screen", @"default": @YES },
            @{ @"key": @"keychainFix", @"title": @"Keep Me Logged In", @"subtitle": @"Keychain and app group fix for sideloaded installs.", @"default": @YES },
        ] },
    ];
}
