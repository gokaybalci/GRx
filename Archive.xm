// Stories Archive. When Instagram shows one of your own stories, GRx saves it (date and a thumbnail) and
// loads its viewers through Instagram's own user-list loader (your normal login, like the follower tracker).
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

static NSDictionary *IGTStarred(void) { // pk → username
    id v = [NSUserDefaults.standardUserDefaults objectForKey:@"grx.starredViewers"];
    return [v isKindOfClass:NSDictionary.class] ? v : @{};
}

#pragma mark - Loading viewers

@interface IGTUserListSource : NSObject
- (instancetype)initWithUserSession:(id)session fetchPath:(NSString *)path endpointLoggingIdentifier:(NSString *)ident;
- (void)setDelegate:(id)delegate;
- (void)fetchData;
- (void)fetchMoreData;
- (NSArray *)allResults;
- (BOOL)moreUsersAvailable;
@end

@interface IGTViewerFetcher : NSObject
@property (nonatomic, strong) IGTUserListSource *source;
@property (nonatomic, copy) NSString *mediaId;
@property (nonatomic, strong) NSMutableArray *viewers;
@property (nonatomic) BOOL running;
@end

static NSMutableArray<NSString *> *gQueue;
static IGTViewerFetcher *gFetcher;
static void IGTFetchNext(void);

static void IGTCommitViewers(NSString *mediaId, NSArray *fresh) {
    NSMutableDictionary *story = IGTStories()[mediaId];
    if (!story) return;
    NSSet *before = [NSSet setWithArray:[story[@"viewers"] valueForKey:@"firstObject"] ?: @[]];
    NSSet *have = [NSSet setWithArray:[fresh valueForKey:@"firstObject"]];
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

@implementation IGTViewerFetcher
- (void)finish:(BOOL)ok {
    if (!self.running) return;
    self.running = NO;
    [self.source setDelegate:nil];
    if (ok) IGTCommitViewers(self.mediaId, self.viewers);
    else IGTLog(@"story viewers stopped: %@ (%lu loaded)", self.mediaId, (unsigned long)self.viewers.count);
    gFetcher = nil;
    IGTFetchNext();
}

- (void)dataSourceDidFinishLoading:(id)source {
    NSMutableArray *list = [NSMutableArray array];
    for (id o in [self.source allResults]) {
        id user = IGTSafeValue(o, @"pk") ? o : IGTSafeValue(o, @"user");
        NSString *pk = [IGTSafeValue(user, @"pk") description];
        id username = IGTSafeValue(user, @"username"), name = IGTSafeValue(user, @"fullName");
        if (pk.length && [username isKindOfClass:NSString.class])
            [list addObject:@[pk, username, [name isKindOfClass:NSString.class] ? name : @""]];
    }
    self.viewers = list;
    if (![self.source moreUsersAvailable] || list.count > 5000) return [self finish:YES];
    // A page every couple of seconds, like a person scrolling the list.
    double delay = 1.5 + arc4random_uniform(1500) / 1000.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.running) [self.source fetchMoreData];
    });
}
- (void)dataSourceDidFailLoad:(id)source { [self finish:NO]; }
- (void)dataSourceDidStartLoading:(id)source {}
- (void)dataSourceDidReceiveNetworkResponse:(id)source {}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [NSMethodSignature signatureWithObjCTypes:"v@:@@@"];
}
- (void)forwardInvocation:(NSInvocation *)inv {}
@end

static void IGTFetchNext(void) {
    if (gFetcher || !gQueue.count) return;
    id session = IGTFindUserSession();
    Class cls = objc_getClass("IGUserListNetworkDataSource");
    if (!session || ![cls instancesRespondToSelector:@selector(initWithUserSession:fetchPath:endpointLoggingIdentifier:)]) return;
    NSString *mediaId = gQueue.firstObject;
    [gQueue removeObjectAtIndex:0];
    IGTViewerFetcher *f = [IGTViewerFetcher new];
    f.mediaId = mediaId;
    f.running = YES;
    f.viewers = [NSMutableArray array];
    NSString *path = [NSString stringWithFormat:@"/media/%@/list_reel_media_viewer/", mediaId];
    f.source = [[cls alloc] initWithUserSession:session fetchPath:path endpointLoggingIdentifier:@"grx_story_archive"];
    [f.source setDelegate:f];
    gFetcher = f;
    [f.source fetchData];
    // If Instagram never answers, give up so the queue keeps moving.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(120 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [f finish:NO]; });
}

static void IGTQueueViewers(NSString *mediaId) {
    if (!gQueue) gQueue = [NSMutableArray array];
    if ([gFetcher.mediaId isEqualToString:mediaId] || [gQueue containsObject:mediaId]) return;
    [gQueue addObject:mediaId];
    IGTFetchNext();
}

// Launch: stories still under 48 hours that expired since their last update, or weren't updated for an hour.
static void IGTRefreshRecentStories(void) {
    if (!IGTFlag(@"keepStoryViewers") || !IGTFlag(@"autoUpdateViewers")) return;
    double now = NSDate.date.timeIntervalSince1970;
    for (NSString *mediaId in IGTStories()) {
        NSDictionary *s = IGTStories()[mediaId];
        double taken = [s[@"taken"] doubleValue], expires = [s[@"expires"] doubleValue] ?: taken + 86400, updated = [s[@"updated"] doubleValue];
        if (now > taken + 48 * 3600) continue;
        if ((now > expires && updated < expires) || now - updated > 3600) IGTQueueViewers(mediaId);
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
    id mediaId = IGTSafeValue(media, @"mediaId");
    if (![mediaId isKindOfClass:NSString.class] || ![mediaId length]) return;
    NSMutableDictionary *story = IGTStories()[mediaId];
    if (!story) {
        NSDate *taken = IGTSafeValue(media, @"takenAtDate"), *expires = IGTSafeValue(media, @"expiringAtDate");
        if (![taken isKindOfClass:NSDate.class]) taken = NSDate.date;
        story = [@{ @"taken": @((long long)taken.timeIntervalSince1970), @"updated": @0, @"viewers": [NSMutableArray array] } mutableCopy];
        if ([expires isKindOfClass:NSDate.class]) story[@"expires"] = @((long long)expires.timeIntervalSince1970);
        IGTStories()[mediaId] = story;
        IGTSaveStories();
        IGTLog(@"story saved: %@", mediaId);
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:IGTThumbFile(mediaId).path]) IGTSaveThumb(mediaId, media);
    // Instagram hides viewers after 48 hours; fetching then would only return nothing.
    double now = NSDate.date.timeIntervalSince1970;
    if (now - [story[@"taken"] doubleValue] < 48 * 3600 && now - [story[@"updated"] doubleValue] > 60) IGTQueueViewers(mediaId);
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
    return @[ @{ @"items": rows, @"footer": rows.count ? @"Saved on this iPhone only."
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
