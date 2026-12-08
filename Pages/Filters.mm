// Filters page: hide feed posts by AI label, paid partnership, date, type, words and more; hide seen or
// muted people from the stories bar. The hooks are in Filters.xm.
#import "../IGT.h"

static void IGTReloadTop(UINavigationController *nav) {
    UIViewController *top = nav.topViewController;
    if ([top respondsToSelector:@selector(reload)]) [top performSelector:@selector(reload)];
}

static NSString *IGTListDetail(NSString *key) {
    NSUInteger n = IGTFilterList(key).count;
    return n ? [NSString stringWithFormat:@"%lu", (unsigned long)n] : @"Off";
}

// An editable list (words or usernames) kept as one newline-separated string.
static NSArray<NSDictionary *> *IGTListPage(NSString *key, NSString *noun, NSString *footer) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *entry in IGTFilterList(key))
        [rows addObject:@{ @"title": entry, @"icon": @"minus.circle", @"action": [^(UINavigationController *nav) {
            IGTConfirm([NSString stringWithFormat:@"Remove \"%@\"?", entry], @"Remove", ^{
                NSMutableArray *list = [IGTFilterList(key) mutableCopy];
                [list removeObject:entry];
                IGTSet(key, [list componentsJoinedByString:@"\n"]);
                IGTReloadTop(nav);
            });
        } copy] }];
    return @[
        @{ @"footer": footer, @"items": @[
            @{ @"title": [@"Add " stringByAppendingString:noun], @"icon": @"plus.circle", @"action": [^(UINavigationController *nav) {
                UIAlertController *a = [UIAlertController alertControllerWithTitle:[@"Add " stringByAppendingString:noun]
                    message:nil preferredStyle:UIAlertControllerStyleAlert];
                [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
                    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
                    f.autocorrectionType = UITextAutocorrectionTypeNo;
                }];
                __weak UIAlertController *weakA = a;
                [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
                [a addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                    NSString *t = [weakA.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (!t.length) return;
                    NSMutableArray *list = [IGTFilterList(key) mutableCopy];
                    if (![list containsObject:t]) [list addObject:t];
                    IGTSet(key, [list componentsJoinedByString:@"\n"]);
                    IGTReloadTop(nav);
                }]];
                [nav presentViewController:a animated:YES completion:nil];
            } copy] },
        ] },
        @{ @"items": rows },
    ];
}

static IGTChoices IGTThreshold(NSString *noun) {
    return [^{
        return @[ @[@"", @"Off"],
                  @[@"<100", [NSString stringWithFormat:@"Fewer than 100 %@", noun]],
                  @[@"<1000", [NSString stringWithFormat:@"Fewer than 1K %@", noun]],
                  @[@"<10000", [NSString stringWithFormat:@"Fewer than 10K %@", noun]],
                  @[@">10000", [NSString stringWithFormat:@"More than 10K %@", noun]],
                  @[@">100000", [NSString stringWithFormat:@"More than 100K %@", noun]],
                  @[@">1000000", [NSString stringWithFormat:@"More than 1M %@", noun]] ];
    } copy];
}

static NSArray<NSDictionary *> *IGTContentTypePage(void) {
    return @[ @{ @"footer": @"Hidden from your home feed.", @"items": @[
        @{ @"key": @"filterFeedPhotos", @"title": @"Hide Photos", @"icon": @"photo", @"default": @NO },
        @{ @"key": @"filterFeedVideos", @"title": @"Hide Videos", @"icon": @"video", @"default": @NO },
        @{ @"key": @"filterFeedCarousels", @"title": @"Hide Carousels", @"icon": @"square.on.square", @"default": @NO },
        @{ @"key": @"filterFeedReels", @"title": @"Hide Reels", @"icon": @"play.rectangle", @"default": @NO },
    ] } ];
}

static NSArray<NSDictionary *> *IGTFeedFiltersPage(void) {
    return @[
        @{ @"items": @[
            @{ @"key": @"feedFilters", @"title": @"Use Filters", @"subtitle": @"For posts on your home feed.", @"default": @YES },
        ] },
        @{ @"title": @"Content", @"items": @[
            @{ @"key": @"filterFeedDate", @"title": @"Date Posted", @"icon": @"calendar", @"default": @"", @"choices": [^{
                return @[ @[@"", @"Off"], @[@"1", @"Older than 1 day"], @[@"3", @"Older than 3 days"],
                          @[@"7", @"Older than a week"], @[@"30", @"Older than a month"] ];
            } copy] },
            @{ @"key": @"filterFeedAI", @"title": @"Hide AI-Labeled", @"icon": @"sparkles", @"default": @YES,
               @"subtitle": @"Posts Instagram marks with \"AI info\"." },
            @{ @"key": @"filterFeedPaid", @"title": @"Hide Paid Partnerships", @"icon": @"bag", @"default": @YES,
               @"subtitle": @"Posts labeled \"Paid partnership\". Ads are in Ads & Clutter." },
            @{ @"title": @"Content Type", @"icon": @"square.grid.2x2", @"page": [^{ return IGTContentTypePage(); } copy],
               @"detail": [^{
                   int n = 0;
                   for (NSString *k in @[@"filterFeedPhotos", @"filterFeedVideos", @"filterFeedCarousels", @"filterFeedReels"]) n += IGTFlag(k);
                   return n ? [NSString stringWithFormat:@"%d hidden", n] : @"Off";
               } copy] },
        ] },
        @{ @"title": @"Words & People", @"items": @[
            @{ @"title": @"Hidden Words", @"icon": @"text.bubble", @"detail": [^{ return IGTListDetail(@"filterFeedWords"); } copy],
               @"page": [^{ return IGTListPage(@"filterFeedWords", @"Word", @"Posts whose caption contains any of these are hidden. Tap a word to remove it."); } copy] },
            @{ @"title": @"Hidden Accounts", @"icon": @"person.crop.circle.badge.xmark", @"detail": [^{ return IGTListDetail(@"filterFeedAccounts"); } copy],
               @"page": [^{ return IGTListPage(@"filterFeedAccounts", @"Username", @"Posts from these usernames are hidden. Tap one to remove it."); } copy] },
        ] },
        @{ @"title": @"Engagement", @"items": @[
            @{ @"key": @"filterFeedLikes", @"title": @"Likes", @"icon": @"heart", @"default": @"", @"choices": IGTThreshold(@"likes") },
            @{ @"key": @"filterFeedComments", @"title": @"Comments", @"icon": @"bubble.right", @"default": @"", @"choices": IGTThreshold(@"comments") },
            @{ @"key": @"filterFeedShares", @"title": @"Shares", @"icon": @"paperplane", @"default": @"", @"choices": IGTThreshold(@"shares") },
        ] },
    ];
}

static NSArray<NSDictionary *> *IGTStoryFiltersPage(void) {
    return @[
        @{ @"items": @[
            @{ @"key": @"storyFilters", @"title": @"Use Filters", @"default": @YES,
               @"subtitle": @"For the stories bar, and the stories you swipe through from it." },
        ] },
        @{ @"title": @"Stories Bar", @"footer": @"Applies the next time the stories bar refreshes.", @"items": @[
            @{ @"key": @"filterStorySeen", @"title": @"Hide Seen Stories", @"icon": @"eye", @"default": @YES,
               @"subtitle": @"Only people with new stories stay in the bar." },
            @{ @"key": @"filterStoryMuted", @"title": @"Hide Muted Accounts", @"icon": @"speaker.slash", @"default": @YES,
               @"subtitle": @"People whose stories you muted in Instagram." },
        ] },
        @{ @"items": @[
            @{ @"title": @"Suggestions & Cards", @"icon": @"rectangle.stack", @"subtitle": @"Suggested accounts, highlights, cards between stories",
               @"page": [^{ return IGTAdsPage(); } copy] },
        ] },
    ];
}

NSArray<NSDictionary *> *IGTFiltersPage(void) {
    return @[ @{ @"items": @[
        @{ @"title": @"Feed", @"icon": @"rectangle.portrait", @"subtitle": @"For posts on your home feed.",
           @"detail": [^{ return IGTOnOff(@"feedFilters"); } copy], @"page": [^{ return IGTFeedFiltersPage(); } copy] },
        @{ @"title": @"Stories", @"icon": @"circle.dashed", @"subtitle": @"For the stories bar.",
           @"detail": [^{ return IGTOnOff(@"storyFilters"); } copy], @"page": [^{ return IGTStoryFiltersPage(); } copy] },
    ] } ];
}
