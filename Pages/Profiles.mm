// Profiles page: action button, follow status labels, profile photo zoom, profile spoofing.
#import "../IGT.h"

// A row that edits a text setting in an alert; empty clears it.
static NSDictionary *IGTSpoofRow(NSString *key, NSString *title, BOOL number) {
    return @{ @"title": title,
              @"detail": [^{ return IGTString(key).length ? IGTString(key) : @"Not set"; } copy],
              @"action": [^(UINavigationController *nav) {
                  UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:@"Leave empty to show the real value."
                                                                      preferredStyle:UIAlertControllerStyleAlert];
                  [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
                      f.text = IGTString(key);
                      f.keyboardType = number ? UIKeyboardTypeNumberPad : UIKeyboardTypeDefault;
                  }];
                  [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
                  [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                      IGTSet(key, [a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
                      UIViewController *page = nav.topViewController;
                      if ([page respondsToSelector:@selector(reload)]) [page performSelector:@selector(reload)];
                  }]];
                  [nav presentViewController:a animated:YES completion:nil];
              } copy] };
}

static NSArray<NSDictionary *> *IGTProfileSpoofingPage(void) {
    IGTChoices verified = ^{ return @[@[@"", @"Unchanged"], @[@"1", @"Verified"]]; };
    return @[
        @{ @"footer": @"Changes how your own profile looks on this device only. Other people keep seeing the real values. "
                      @"Each Instagram account on this phone has its own values.", @"items": @[
            @{ @"key": @"profileSpoof", @"title": @"Profile Spoofing", @"default": @NO },
        ] },
        @{ @"title": @"Values", @"items": @[
            IGTSpoofRow(@"spoofName", @"Name", NO),
            IGTSpoofRow(@"spoofPosts", @"Posts", YES),
            IGTSpoofRow(@"spoofFollowers", @"Followers", YES),
            IGTSpoofRow(@"spoofFollowing", @"Following", YES),
            @{ @"key": @"spoofVerified", @"title": @"Verified Badge", @"default": @"", @"choices": verified },
        ] },
    ];
}

NSArray<NSDictionary *> *IGTProfilesPage(void) {
    IGTChoices tap = ^{ return @[@[@"menu", @"Show Menu"], @[@"info", @"Profile Info"], @[@"picture", @"View Profile Picture"],
                                 @[@"savePicture", @"Save Profile Picture"], @[@"username", @"Copy Username"], @[@"link", @"Copy Profile Link"]]; };
    IGTChoices styles = ^{ return @[@[@"tinted", @"Tinted"], @[@"filled", @"Filled"], @[@"outlined", @"Outlined"], @[@"text", @"Text Only"]]; };
    return @[
        @{ @"items": @[
            @{ @"key": @"profileActionButton", @"title": @"Action Button", @"default": @YES,
               @"subtitle": @"View and copy info, save the profile picture and more, from a button at the top of profiles." },
            @{ @"key": @"profileActionTap", @"title": @"Customize Menu", @"default": @"menu", @"choices": tap,
               @"subtitle": @"What a tap does. Any choice but Show Menu still opens the menu on a long-press." },
        ] },
        @{ @"title": @"Follow Status", @"footer": @"Shows whether someone follows you back.", @"items": @[
            @{ @"key": @"followsYouLabel", @"title": @"On Profiles", @"default": @YES },
            @{ @"key": @"followLabelStyle", @"title": @"Profile Label Style", @"default": @"tinted", @"choices": styles },
            @{ @"key": @"followsYouLabelLists", @"title": @"In Followers & Following Lists", @"default": @NO,
               @"subtitle": @"Show the label in followers and following lists, under each user's Follow/Message button. "
                            @"In your own lists only \"Doesn't follow you\" is shown." },
        ] },
        @{ @"footer": @"Spoofing your profile info only works on your device, other users won't be able to see these values.", @"items": @[
            @{ @"key": @"profilePhotoZoom", @"title": @"Hold to Zoom Profile Photo", @"default": @NO },
            @{ @"title": @"Profile Spoofing", @"page": [^{ return IGTProfileSpoofingPage(); } copy],
               @"detail": [^{ return IGTOnOff(@"profileSpoof"); } copy] },
        ] },
    ];
}
