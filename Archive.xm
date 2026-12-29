// Stories Archive. When Instagram shows one of your own stories, GRx saves it (date and a thumbnail) and
// loads its viewers from Instagram's web API as your logged-in account, the way Sparkle reads the list.
// On launch it refreshes stories that just expired, before Instagram hides viewers at 48 hours.
// Viewer lists only grow: people Instagram stops listing stay saved. Data stays in Documents/GRx-stories.
#import "IGT.h"

static NSMutableDictionary *gStories; // mediaId → story; main thread only

static NSURL *IGTStoriesDir(void) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [docs URLByAppendingPathComponent:@"GRx-stories" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}
static NSURL *IGTStoriesFile(void) { return [IGTStoriesDir() URLByAppendingPathComponent:@"stories.json"]; }
static NSURL *IGTThumbFile(NSString *mediaId) { return [IGTStoriesDir() URLByAppendingPathComponent:[mediaId stringByAppendingString:@".jpg"]]; }

// Each story: taken, expires, updated (epoch seconds), viewers: [[pk, username, full name], ...] in Instagram's order.
static NSMutableDictionary *IGTStories(void) {
    if (!gStories) {
        NSData *raw = [NSData dataWithContentsOfURL:IGTStoriesFile()];
        id json = raw ? [NSJSONSerialization JSONObjectWithData:raw options:NSJSONReadingMutableContainers error:nil] : nil;
        gStories = [json isKindOfClass:NSMutableDictionary.class] ? json : [NSMutableDictionary dictionary];
    }
    return gStories;
}
static void IGTSaveStories(void) {
    [[NSJSONSerialization dataWithJSONObject:IGTStories() options:0 error:nil] writeToURL:IGTStoriesFile() atomically:YES];
}

// Whether a saved story is the signed-in account's: its recorded owner (0.9.52 on), else the owner part of its
// media id ("<media>_<owner>"). With neither, every account sees it, as before.
static BOOL IGTStoryIsMine(NSString *mediaId) {
    id owner = IGTStories()[mediaId][@"owner"];
    NSRange r = [mediaId rangeOfString:@"_" options:NSBackwardsSearch];
    if (!owner && r.location != NSNotFound) owner = [mediaId substringFromIndex:NSMaxRange(r)];
    return !owner || [owner isEqual:[NSUserDefaults.standardUserDefaults stringForKey:@"grx.myPK"]];
}

static NSDictionary *IGTStarred(void) { // pk → username, per account (IGTNoteAccount swaps it)
    id v = [NSUserDefaults.standardUserDefaults objectForKey:@"grx.starredViewers"];
    return [v isKindOfClass:NSDictionary.class] ? v : @{};
}

#pragma mark - Loading viewers

static NSMutableArray<NSString *> *gQueue;
static NSString *gFetching; // mediaId being loaded, main thread only
static void IGTFetchNext(void);

static void IGTCommitViewers(NSString *mediaId, NSArray *fresh) {
    NSMutableDictionary *story = IGTStories()[mediaId];
    if (!story) return;
    // Not valueForKey:@"firstObject": on an array of arrays KVC forwards the key into the inner arrays' strings and throws.
    NSMutableSet *before = [NSMutableSet set], *have = [NSMutableSet set];
    for (NSArray *v in story[@"viewers"]) [before addObject:v.firstObject];
    for (NSArray *v in fresh) [have addObject:v.firstObject];
    NSMutableArray *merged = [fresh mutableCopy], *names = [NSMutableArray array];
    for (NSArray *v in story[@"viewers"]) if (![have containsObject:v.firstObject]) [merged addObject:v];
    NSUInteger added = 0;
    for (NSArray *v in fresh) {
        if ([before containsObject:v[0]]) continue;
        added++;
        if (IGTStarred()[v[0]]) [names addObject:[@"@" stringByAppendingString:v[1]]];
    }
    story[@"viewers"] = merged;
    story[@"updated"] = @((long long)NSDate.date.timeIntervalSince1970);
    IGTSaveStories();
    IGTLog(@"story viewers saved: %@ (%lu new, %lu total)", mediaId, (unsigned long)added, (unsigned long)merged.count);
    if (!IGTFlag(@"starredViewerAlert")) return;
    if (names.count) IGTToast([NSString stringWithFormat:@"%@ viewed your story", [names componentsJoinedByString:@", "]]);
}

static NSString *IGTJSONText(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

static void IGTFinishFetch(NSString *mediaId, NSArray *viewers, NSString *failure) {
    if (failure) IGTLog(@"story viewers stopped: %@ (%@, %lu loaded)", mediaId, failure, (unsigned long)viewers.count);
    else IGTCommitViewers(mediaId, viewers);
    gFetching = nil;
    if (failure) { [gQueue removeAllObjects]; return; } // rate limited, signed out or offline: don't hit the next story
    // Like a person opening the next story's list, not a burst.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((2.0 + arc4random_uniform(2000) / 1000.0) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ IGTFetchNext(); });
}

// One page of the viewers list, read the way Sparkle (458) reads it: "viewers" (older answers: "users"), each
// either a user or wrapping one in "user"; pk / pk_id / id. Instagram's own user-list loader only reads "users",
// so in 458 it found nobody.
static void IGTFetchViewersPage(NSString *mediaId, NSString *maxId, NSMutableArray *viewers) {
    NSString *path = [NSString stringWithFormat:@"media/%@/list_reel_media_viewer/?story_has_interactive_stickers=false", mediaId];
    if (maxId) path = [path stringByAppendingFormat:@"&max_id=%@",
                          [maxId stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
    NSURLRequest *req = IGTWebAPIRequest(path);
    if (!req) return IGTFinishFetch(mediaId, viewers, @"signed out");
    [[IGTWebAPISession() dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSInteger status = [resp isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![json isKindOfClass:NSDictionary.class] || status != 200)
                return IGTFinishFetch(mediaId, viewers, [NSString stringWithFormat:@"HTTP %ld", (long)status]);
            id list = json[@"viewers"] ?: json[@"users"];
            for (id entry in [list isKindOfClass:NSArray.class] ? list : @[]) {
                id user = [entry isKindOfClass:NSDictionary.class] && [entry[@"user"] isKindOfClass:NSDictionary.class] ? entry[@"user"] : entry;
                if (![user isKindOfClass:NSDictionary.class]) continue;
                NSString *pk = IGTJSONText(user[@"pk"]) ?: IGTJSONText(user[@"pk_id"]) ?: IGTJSONText(user[@"id"]);
                NSString *username = IGTJSONText(user[@"username"]), *name = IGTJSONText(user[@"full_name"]);
                if (pk.length && username.length) [viewers addObject:@[pk, username, name ?: @""]];
            }
            NSString *next = IGTJSONText(json[@"next_max_id"]);
            BOOL more = next.length && (!json[@"more_available"] || [json[@"more_available"] boolValue]);
            if (!more || viewers.count > 5000) return IGTFinishFetch(mediaId, viewers, nil);
            // A page every couple of seconds, like a person scrolling the list.
            double delay = 1.5 + arc4random_uniform(1500) / 1000.0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                IGTFetchViewersPage(mediaId, next, viewers);
            });
        });
    }] resume];
}

static void IGTFetchNext(void) {
    // Viewers load with the signed-in account's login: another account's stories wait until it's back.
    while (gQueue.count && !IGTStoryIsMine(gQueue.firstObject)) [gQueue removeObjectAtIndex:0];
    if (gFetching || !gQueue.count) return;
    gFetching = gQueue.firstObject;
    [gQueue removeObjectAtIndex:0];
    IGTFetchViewersPage(gFetching, nil, [NSMutableArray array]);
}

static void IGTQueueViewers(NSString *mediaId) {
    if (!gQueue) gQueue = [NSMutableArray array];
    if ([gFetching isEqualToString:mediaId] || [gQueue containsObject:mediaId]) return;
    [gQueue addObject:mediaId];
    IGTFetchNext();
}

// Launch: stories still under 48 hours that expired since their last update, or weren't updated for 15 minutes.
static void IGTRefreshRecentStories(void) {
    if (!IGTFlag(@"keepStoryViewers") || !IGTFlag(@"autoUpdateViewers")) return;
    double now = NSDate.date.timeIntervalSince1970;
    for (NSString *mediaId in IGTStories()) {
        NSDictionary *s = IGTStories()[mediaId];
        double taken = [s[@"taken"] doubleValue], expires = [s[@"expires"] doubleValue] ?: taken + 86400, updated = [s[@"updated"] doubleValue];
        if (now > taken + 48 * 3600) continue;
        if ((now > expires && updated < expires) || now - updated > 900) IGTQueueViewers(mediaId);
    }
}

#pragma mark - Recording your stories

static void IGTSaveThumb(NSString *mediaId, id media) {
    id photo = [media respondsToSelector:@selector(photo)] ? [media photo] : nil;
    id url = [photo respondsToSelector:@selector(imageURLForWidth:)] ? [photo imageURLForWidth:240] : nil;
    if ([url isKindOfClass:NSString.class]) url = [NSURL URLWithString:url];
    if (![url isKindOfClass:NSURL.class]) return;
    NSURL *file = IGTThumbFile(mediaId);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        if (data.length && [UIImage imageWithData:data]) [data writeToURL:file atomically:YES];
    }] resume];
}

static void IGTRecordStory(id item, id session) {
    if (!IGTFlag(@"keepStoryViewers")) return;
    id media = [item isKindOfClass:objc_getClass("IGMedia")] ? item : ([item respondsToSelector:@selector(media)] ? [item media] : nil);
    NSString *mine = [IGTSafeValue(session, @"pk") description];
    id owner = IGTSafeValue(media, @"user") ?: IGTSafeValue(media, @"owner");
    if (!mine.length || ![[IGTSafeValue(owner, @"pk") description] isEqualToString:mine]) return;
    IGTNoteAccount(mine);
    id mediaId = IGTSafeValue(media, @"mediaId");
    if (![mediaId isKindOfClass:NSString.class] || ![mediaId length]) return;
    NSMutableDictionary *story = IGTStories()[mediaId];
    if (!story) {
        NSDate *taken = IGTSafeValue(media, @"takenAtDate"), *expires = IGTSafeValue(media, @"expiringAtDate");
        if (![taken isKindOfClass:NSDate.class]) taken = NSDate.date;
        story = [@{ @"taken": @((long long)taken.timeIntervalSince1970), @"updated": @0, @"viewers": [NSMutableArray array] } mutableCopy];
        if ([expires isKindOfClass:NSDate.class]) story[@"expires"] = @((long long)expires.timeIntervalSince1970);
        IGTStories()[mediaId] = story;
        IGTLog(@"story saved: %@", mediaId);
    }
    if (![story[@"owner"] isEqual:mine]) { story[@"owner"] = mine; IGTSaveStories(); }
    if (![NSFileManager.defaultManager fileExistsAtPath:IGTThumbFile(mediaId).path]) IGTSaveThumb(mediaId, media);
    // Instagram hides viewers after 48 hours; fetching then would only return nothing.
    double now = NSDate.date.timeIntervalSince1970;
    if (now - [story[@"taken"] doubleValue] < 48 * 3600 && now - [story[@"updated"] doubleValue] > 900) IGTQueueViewers(mediaId);
}

// The reel (IGStoryViewerViewModel: owner + items): the viewer's focusedModelItem (as Regram reads it) or the
// section controller's viewModel. Called from the story overlay (Stories.xm) each time a new story shows.
void IGTArchiveReel(id viewer) {
    if (!IGTFlag(@"keepStoryViewers")) return;
    id model = IGTSafeValue(viewer, @"focusedModelItem") ?: IGTSafeValue(viewer, @"viewModel");
    id items = IGTSafeValue(model, @"mediaItems") ?: IGTSafeValue(model, @"items");
    id session = IGTIvar(viewer, "_userSession") ?: IGTFindUserSession();
    for (id item in [items isKindOfClass:NSArray.class] ? items : @[]) IGTRecordStory(item, session);
    IGTRecordStory(IGTSafeValue(viewer, @"currentStoryItem"), session); // in case the reel model is stale
}

#pragma mark - Archive screens

static NSString *IGTStoryDate(double t) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateStyle = NSDateFormatterMediumStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}

static NSDictionary *IGTViewerRow(NSArray *v, NSString *subtitle) {
    NSString *pk = v[0], *username = v[1];
    BOOL starred = IGTStarred()[pk] != nil;
    return @{ @"title": [@"@" stringByAppendingString:username], @"subtitle": subtitle,
              @"icon": starred ? @"star.fill" : @"star",
              @"action": [^(UINavigationController *nav) {
                  NSMutableDictionary *s = [IGTStarred() mutableCopy];
                  if (s[pk]) [s removeObjectForKey:pk]; else s[pk] = username;
                  [NSUserDefaults.standardUserDefaults setObject:s forKey:@"grx.starredViewers"];
              } copy] };
}

static NSArray<NSDictionary *> *IGTStoryViewersPage(NSString *mediaId) {
    NSDictionary *story = IGTStories()[mediaId];
    if (!story) return @[ @{ @"footer": @"This story was deleted.", @"items": @[] } ];
    NSArray *viewers = story[@"viewers"];
    NSMutableArray *sections = [NSMutableArray array];
    if (IGTFlag(@"pinStarredViewers") && IGTStarred().count) {
        NSMutableDictionary *seen = [NSMutableDictionary dictionary];
        for (NSArray *v in viewers) seen[v[0]] = v;
        NSMutableArray *viewed = [NSMutableArray array], *missed = [NSMutableArray array];
        NSDictionary *starred = IGTStarred();
        for (NSString *pk in [starred keysSortedByValueUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
            if (seen[pk]) [viewed addObject:IGTViewerRow(seen[pk], @"Viewed")];
            else [missed addObject:IGTViewerRow(@[pk, starred[pk]], @"Didn't view")];
        }
        [viewed addObjectsFromArray:missed];
        [sections addObject:@{ @"title": @"Starred", @"items": viewed }];
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *v in viewers) [rows addObject:IGTViewerRow(v, [v[2] length] ? v[2] : @"")];
    double updated = [story[@"updated"] doubleValue];
    [sections addObject:@{ @"title": [NSString stringWithFormat:@"Viewers (%lu)", (unsigned long)viewers.count], @"items": rows,
        @"footer": updated ? [NSString stringWithFormat:@"Tap a person to star them. Updated %@.", IGTStoryDate(updated)]
                           : @"Viewers haven't loaded yet. Open this story in Instagram while it's under 48 hours old." }];
    [sections addObject:@{ @"items": @[
        @{ @"title": @"Delete Story", @"icon": @"trash", @"action": [^(UINavigationController *nav) {
            IGTConfirm(@"Delete this story and its viewers from GRx?", @"Delete", ^{
                [IGTStories() removeObjectForKey:mediaId];
                IGTSaveStories();
                [NSFileManager.defaultManager removeItemAtURL:IGTThumbFile(mediaId) error:nil];
                [nav popViewControllerAnimated:YES];
            });
        } copy] },
    ] }];
    return sections;
}

static NSArray<NSDictionary *> *IGTArchiveListPage(void) {
    NSDictionary *stories = IGTStories();
    NSArray *ids = [stories.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [stories[b][@"taken"] compare:stories[a][@"taken"]];
    }];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *mediaId in ids) {
        if (!IGTStoryIsMine(mediaId)) continue;
        NSDictionary *s = stories[mediaId];
        UIImage *thumb = [UIImage imageWithContentsOfFile:IGTThumbFile(mediaId).path];
        NSMutableDictionary *row = [@{ @"title": IGTStoryDate([s[@"taken"] doubleValue]),
            @"subtitle": [NSString stringWithFormat:@"%lu viewers", (unsigned long)[s[@"viewers"] count]],
            @"action": [^(UINavigationController *nav) {
                [nav pushViewController:IGTPageViewController(@"Viewers", ^{ return IGTStoryViewersPage(mediaId); }) animated:YES];
            } copy] } mutableCopy];
        if (thumb) row[@"image"] = thumb; else row[@"icon"] = @"photo";
        [rows addObject:row];
    }
    return @[ @{ @"items": rows, @"footer": rows.count ? @"Saved on this iPhone only. Each Instagram account has its own archive."
        : @"No stories saved yet. Open one of your own stories in Instagram and GRx saves it with its viewers." } ];
}

void IGTOpenStoriesArchive(UINavigationController *nav) {
    [nav pushViewController:IGTPageViewController(@"Stories Archive", ^{ return IGTArchiveListPage(); }) animated:YES];
}

%ctor {
    if (IGTIsExtension()) return;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ IGTRefreshRecentStories(); });
    }];
}
