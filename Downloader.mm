#import "IGT.h"
#import <Photos/Photos.h>

static NSURL *IGTAsURL(id v) {
    if ([v isKindOfClass:NSURL.class]) return v;
    if ([v isKindOfClass:NSString.class]) return [NSURL URLWithString:v];
    return nil;
}

// A video's progressive MP4s (watermark-free, with audio), tallest first, as @{url, height}.
static NSArray<NSDictionary *> *IGTVideoVersions(id video) {
    NSMutableArray *out = [NSMutableArray array];
    id versions = [video respondsToSelector:@selector(videoVersions)] ? [video videoVersions] : nil;
    if (![versions isKindOfClass:NSArray.class]) return out;
    for (id v in versions) {
        NSURL *u = IGTAsURL(IGTSafeValue(v, @"urlString") ?: IGTSafeValue(v, @"url"));
        NSInteger h = [IGTSafeValue(v, @"height") integerValue];
        if (u && h > 0 && ![[out valueForKey:@"height"] containsObject:@(h)]) [out addObject:@{ @"url": u, @"height": @(h) }];
    }
    [out sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"height" ascending:NO]]];
    return out;
}

static NSURL *IGTBestCandidate(NSDictionary *item);

// What a player can open: the tallest progressive MP4, else the URL Instagram picked for this network
// (on 460 that one can be empty while the versions are there).
NSURL *IGTPlayableVideoURL(id video) {
    NSURL *u = IGTVideoVersions(video).firstObject[@"url"];
    if (!u && [video respondsToSelector:@selector(videoURLForCurrentNetworkConditions)]) u = IGTAsURL([video videoURLForCurrentNetworkConditions]);
    return u;
}

static NSArray *IGTItems(id<IGTMediaLike> media) {
    id items = [media respondsToSelector:@selector(items)] ? media.items : nil;
    return ([items isKindOfClass:NSArray.class] && [items count]) ? items : @[media];
}

static id IGTVideoOf(id<IGTMediaLike> m) {
    return [m respondsToSelector:@selector(video)] ? m.video : nil;
}

// IGMedia's pk ("<media id>_<owner id>" or just the id); nil for the views that stand in for reels.
static NSString *IGTMediaPk(id m) {
    id pk = [m isKindOfClass:UIView.class] ? nil : IGTSafeValue(m, @"pk");
    if ([pk isKindOfClass:NSNumber.class]) pk = [pk stringValue];
    return [pk isKindOfClass:NSString.class] && [pk length] ? pk : nil;
}

// One target per photo/video, @{url, video, index, key}; a carousel yields all of its items. Videos take
// the highest version, or the middle one on Medium; with no versions, the URL Instagram picked for the
// current network. `key` identifies the item for the duplicate warning.
static NSArray<NSDictionary *> *IGTMediaURLs(id<IGTMediaLike> media) {
    BOOL mediumVideo = [IGTString(@"downloadQuality") isEqualToString:@"smaller"];
    double photoWidth = [IGTString(@"photoQuality") isEqualToString:@"standard"] ? 1080 : 10000; // 10000: largest
    NSMutableArray *out = [NSMutableArray array];
    NSArray *items = IGTItems(media);
    for (NSUInteger i = 0; i < items.count; i++) {
        id<IGTMediaLike> m = items[i];
        NSURL *u = nil;
        BOOL isVideo = NO;
        id video = IGTVideoOf(m);
        if (video) {
            NSArray *versions = IGTVideoVersions(video);
            u = versions.count ? versions[mediumVideo ? versions.count / 2 : 0][@"url"] : nil;
            if (!u && [video respondsToSelector:@selector(videoURLForCurrentNetworkConditions)])
                u = IGTAsURL([video videoURLForCurrentNetworkConditions]);
            isVideo = u != nil;
        }
        id photo = !u && [m respondsToSelector:@selector(photo)] ? m.photo : nil;
        if (photo && [photo respondsToSelector:@selector(imageURLForWidth:)]) u = IGTAsURL([photo imageURLForWidth:photoWidth]);
        // 458: imageURLForWidth: can come back empty; the media's raw field cache still holds image_versions2 (RyukGram reads it too).
        if (!u && !isVideo) u = IGTBestCandidate(IGTSafeValue(m, @"fieldCache"));
        if (!u) continue;
        NSString *key = [IGTMediaPk(m) componentsSeparatedByString:@"_"].firstObject ?: u.lastPathComponent;
        [out addObject:@{ @"url": u, @"video": @(isVideo), @"index": @(i), @"key": key }];
    }
    return out;
}

#pragma mark - Original-size photos

// The logged-in account's session cookie, read from Instagram's "Bearer IGT:2:<base64 JSON>" auth header.
static NSString *IGTSessionCookie(void) {
    id session = IGTFindUserSession();
    id header = IGTSafeValue(IGTSafeValue(session, @"authHeaderManager"), @"authHeader");
    if (![header isKindOfClass:NSString.class]) return nil;
    NSRange r = [header rangeOfString:@"IGT:2:"];
    if (r.location == NSNotFound) return nil;
    NSData *raw = [[NSData alloc] initWithBase64EncodedString:[header substringFromIndex:NSMaxRange(r)]
                                                      options:NSDataBase64DecodingIgnoreUnknownCharacters];
    NSDictionary *auth = raw ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil] : nil;
    if (![auth isKindOfClass:NSDictionary.class] || ![auth[@"sessionid"] isKindOfClass:NSString.class]) return nil;
    return [NSString stringWithFormat:@"sessionid=%@; ds_user_id=%@", auth[@"sessionid"], auth[@"ds_user_id"] ?: @""];
}

// A GET to Instagram's web API (www.instagram.com/api/v1/<path>) as the logged-in account, or nil when signed out.
NSURLRequest *IGTWebAPIRequest(NSString *path) {
    NSString *cookie = IGTSessionCookie();
    if (!cookie) return nil;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:
        [@"https://www.instagram.com/api/v1/" stringByAppendingString:path]]];
    req.timeoutInterval = 8;
    [req setValue:cookie forHTTPHeaderField:@"Cookie"];
    [req setValue:@"936619743392459" forHTTPHeaderField:@"X-IG-App-ID"]; // instagram.com's web app
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        forHTTPHeaderField:@"User-Agent"];
    return req;
}

// Ephemeral: keeps the web cookie out of Instagram's own storage.
NSURLSession *IGTWebAPISession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration]; });
    return session;
}

// Widest image_versions2 candidate of a media item from the web API.
static NSURL *IGTBestCandidate(NSDictionary *item) {
    NSArray *candidates = [item isKindOfClass:NSDictionary.class] ? item[@"image_versions2"][@"candidates"] : nil;
    NSDictionary *best = nil;
    for (NSDictionary *c in [candidates isKindOfClass:NSArray.class] ? candidates : @[])
        if ([c isKindOfClass:NSDictionary.class] && [c[@"width"] doubleValue] > [best[@"width"] doubleValue]) best = c;
    return IGTAsURL(best[@"url"]);
}

// Swaps photo URLs for the originals from Instagram's web API (one request per post). Any failure keeps
// the app's URLs, so a download never fails because of this.
static void IGTOriginalPhotos(id media, NSArray<NSDictionary *> *targets, void (^done)(NSArray<NSDictionary *> *)) {
    NSString *pk = IGTMediaPk(media);
    BOOL hasPhoto = [[targets valueForKey:@"video"] containsObject:@NO];
    NSURLRequest *req = IGTFlag(@"originalPhotos") && hasPhoto && pk
        ? IGTWebAPIRequest([NSString stringWithFormat:@"media/%@/info/", [pk componentsSeparatedByString:@"_"].firstObject]) : nil;
    if (!req) {
        if (IGTFlag(@"originalPhotos") && hasPhoto) IGTLog(@"original photos: no pk (%@) or session cookie", pk);
        done(targets);
        return;
    }
    [[IGTWebAPISession() dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *list = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        NSDictionary *post = [list isKindOfClass:NSArray.class] ? list.firstObject : nil;
        NSArray *carousel = [post isKindOfClass:NSDictionary.class] ? post[@"carousel_media"] : nil;
        NSMutableArray *out = [targets mutableCopy];
        NSInteger swapped = 0;
        for (NSUInteger i = 0; i < out.count; i++) {
            if ([out[i][@"video"] boolValue]) continue;
            NSUInteger index = [out[i][@"index"] unsignedIntegerValue];
            id item = [carousel isKindOfClass:NSArray.class] ? (index < carousel.count ? carousel[index] : nil) : post;
            NSURL *u = IGTBestCandidate(item);
            if (!u) continue;
            NSMutableDictionary *t = [out[i] mutableCopy];
            t[@"url"] = u;
            out[i] = t;
            swapped++;
        }
        IGTLog(@"original photos: %ld swapped (HTTP %ld, %@)", (long)swapped, (long)((NSHTTPURLResponse *)resp).statusCode, err);
        dispatch_async(dispatch_get_main_queue(), ^{ done(out); });
    }] resume];
}

#pragma mark - Duplicates

static NSString *const kSavedKeys = @"IGTSavedMediaKeys";

static BOOL IGTSavedBefore(NSArray<NSDictionary *> *targets) {
    NSSet *saved = [NSSet setWithArray:[NSUserDefaults.standardUserDefaults arrayForKey:kSavedKeys] ?: @[]];
    for (NSDictionary *t in targets) if ([saved containsObject:t[@"key"]]) return YES;
    return NO;
}

static void IGTRememberSaved(NSString *key) { // main queue only
    NSMutableArray *keys = [[NSUserDefaults.standardUserDefaults arrayForKey:kSavedKeys] ?: @[] mutableCopy];
    [keys removeObject:key];
    [keys addObject:key];
    if (keys.count > 5000) [keys removeObjectsInRange:NSMakeRange(0, keys.count - 5000)];
    [NSUserDefaults.standardUserDefaults setObject:keys forKey:kSavedKeys];
}

#pragma mark - Progress banner and haptics

static void IGTVibrate(NSInteger kind) { // 0 tick, 1 success, 2 failure
    if (!IGTFlag(@"downloadHaptics")) return;
    if (kind == 0) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    else [[UINotificationFeedbackGenerator new] notificationOccurred:kind == 1 ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeError];
}

// A banner under the status bar showing "Downloading 1 of 3" and a progress bar; one at a time.
@interface IGTDownloadBanner : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIProgressView *bar;
@end

@implementation IGTDownloadBanner
+ (instancetype)show {
    UIWindow *window = IGTKeyWindow();
    if (!window) return nil;
    IGTDownloadBanner *b = [[self alloc] initWithFrame:CGRectMake(16, window.safeAreaInsets.top + 8, window.bounds.size.width - 32, 52)];
    b.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    b.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.95];
    b.layer.cornerRadius = 14;
    b.label = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, b.bounds.size.width - 32, 22)];
    b.label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    b.label.textColor = UIColor.whiteColor;
    b.label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    b.bar = [[UIProgressView alloc] initWithFrame:CGRectMake(16, 36, b.bounds.size.width - 32, 4)];
    b.bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    b.bar.progressTintColor = UIColor.whiteColor;
    b.bar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.2];
    [b addSubview:b.label];
    [b addSubview:b.bar];
    [window addSubview:b];
    b.transform = CGAffineTransformMakeTranslation(0, -100);
    [UIView animateWithDuration:0.25 animations:^{ b.transform = CGAffineTransformIdentity; }];
    return b;
}

- (void)finishWithText:(NSString *)text {
    self.label.text = text;
    self.bar.progress = 1;
    [UIView animateWithDuration:0.3 delay:1.5 options:0 animations:^{ self.transform = CGAffineTransformMakeTranslation(0, -100); }
                     completion:^(BOOL done) { [self removeFromSuperview]; }];
}
@end

#pragma mark - Saving

// The "GRx" album in Photos, created on first use; nil if Photos won't give it. Call off the main queue.
static PHAssetCollection *IGTAlbum(void) {
    PHFetchOptions *opts = [PHFetchOptions new];
    opts.predicate = [NSPredicate predicateWithFormat:@"title == %@", @"GRx"];
    PHAssetCollection *album = [PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeAlbum
                                                                         subtype:PHAssetCollectionSubtypeAny options:opts].firstObject;
    if (album) return album;
    __block NSString *albumID = nil;
    NSError *err = nil;
    [PHPhotoLibrary.sharedPhotoLibrary performChangesAndWait:^{
        albumID = [PHAssetCollectionChangeRequest creationRequestForAssetCollectionWithTitle:@"GRx"].placeholderForCreatedAssetCollection.localIdentifier;
    } error:&err];
    if (!albumID) IGTLog(@"album create failed: %@", err);
    return albumID ? [PHAssetCollection fetchAssetCollectionsWithLocalIdentifiers:@[albumID] options:nil].firstObject : nil;
}

static void IGTSaveFile(NSURL *file, BOOL isVideo, PHAssetCollection *album, void (^done)(BOOL ok)) {
    [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
        PHAssetChangeRequest *req = isVideo ? [PHAssetCreationRequest creationRequestForAssetFromVideoAtFileURL:file]
                                            : [PHAssetCreationRequest creationRequestForAssetFromImageAtFileURL:file];
        if (album && req.placeholderForCreatedAsset)
            [[PHAssetCollectionChangeRequest changeRequestForAssetCollection:album] addAssets:@[req.placeholderForCreatedAsset]];
    } completionHandler:^(BOOL ok, NSError *err) {
        if (!ok) IGTLog(@"save failed: %@", err);
        [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        done(ok);
    }];
}

static void IGTDownloadTargets(NSArray<NSDictionary *> *targets) {
    BOOL useAlbum = IGTFlag(@"saveToAlbum"); // finding the album needs read access, not just add-only
    [PHPhotoLibrary requestAuthorizationForAccessLevel:useAlbum ? PHAccessLevelReadWrite : PHAccessLevelAddOnly
                                               handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            dispatch_async(dispatch_get_main_queue(), ^{ IGTToast(@"Allow Photos access to save"); });
            return;
        }
        PHAssetCollection *album = useAlbum ? IGTAlbum() : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL banner = [IGTString(@"downloadProgress") isEqualToString:@"banner"];
            IGTDownloadBanner *bar = banner ? [IGTDownloadBanner show] : nil;
            NSProgress *total = [NSProgress progressWithTotalUnitCount:targets.count];
            __block NSInteger saved = 0, finished = 0; // only touched on the main queue
            void (^refresh)(void) = ^{
                bar.label.text = targets.count == 1 ? @"Downloading…"
                    : [NSString stringWithFormat:@"Downloading %ld of %lu", (long)MIN(finished + 1, (NSInteger)targets.count), (unsigned long)targets.count];
                [bar.bar setProgress:total.fractionCompleted animated:YES];
            };
            refresh();
            NSTimer *timer = bar ? [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t) { refresh(); }] : nil;
            IGTVibrate(0);
            dispatch_group_t group = dispatch_group_create();
            for (NSDictionary *t in targets) {
                BOOL isVideo = [t[@"video"] boolValue];
                dispatch_group_enter(group);
                void (^finish)(BOOL) = ^(BOOL ok) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        finished++;
                        if (ok) { saved++; IGTRememberSaved(t[@"key"]); }
                        if (targets.count > 1) IGTVibrate(0);
                        dispatch_group_leave(group);
                    });
                };
                NSURLSessionDownloadTask *task = [NSURLSession.sharedSession downloadTaskWithURL:t[@"url"]
                                                                                completionHandler:^(NSURL *tmp, NSURLResponse *r, NSError *err) {
                    if (!tmp) {
                        IGTLog(@"download failed: %@", err);
                        finish(NO);
                        return;
                    }
                    // The temp file is deleted when this block returns, so move it first; Photos needs the extension.
                    NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:isVideo ? @"mp4" : @"jpg"]];
                    if (![NSFileManager.defaultManager moveItemAtURL:tmp toURL:file error:&err]) {
                        IGTLog(@"move failed: %@", err);
                        finish(NO);
                        return;
                    }
                    IGTSaveFile(file, isVideo, album, finish);
                }];
                [total addChild:task.progress withPendingUnitCount:1];
                [task resume];
            }
            dispatch_group_notify(group, dispatch_get_main_queue(), ^{
                [timer invalidate];
                NSString *where = album ? @"the GRx album" : @"Photos";
                NSString *text = saved == (NSInteger)targets.count
                    ? [NSString stringWithFormat:@"Saved %ld to %@", (long)saved, where]
                    : [NSString stringWithFormat:@"Saved %ld of %lu", (long)saved, (unsigned long)targets.count];
                IGTVibrate(saved == (NSInteger)targets.count ? 1 : 2);
                if (bar) [bar finishWithText:text];
                else IGTToast(text);
            });
        });
    }];
}

// Settings decide quality and extras; the confirm guards against a stray tap while liking.
void IGTDownloadMedia(id media) {
    NSArray *targets = media ? IGTMediaURLs(media) : @[];
    if (!targets.count) {
        IGTLog(@"no downloadable URL on %@", [media class]);
        IGTToast(@"Nothing to download");
        return;
    }
    void (^go)(void) = ^{ IGTOriginalPhotos(media, targets, ^(NSArray *t) { IGTDownloadTargets(t); }); };
    if (IGTFlag(@"warnDuplicates") && IGTSavedBefore(targets)) IGTConfirm(@"You saved this before. Save again?", @"Save Again", go);
    else if (IGTFlag(@"confirmDownloads")) IGTConfirm(@"Save to Photos?", @"Save", go);
    else go();
}

// Audio page: downloads the track, then the share sheet saves it to Files or sends it on.
void IGTDownloadAudio(NSURL *url, NSString *title) {
    if (!url) { IGTToast(@"No audio to download"); return; }
    IGTToast(@"Downloading audio…");
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *tmp, NSURLResponse *r, NSError *err) {
        NSString *ext = url.pathExtension.length ? url.pathExtension : @"m4a";
        NSString *name = [[title componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\\"]]
                          componentsJoinedByString:@"-"];
        NSURL *dir = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *file = [dir URLByAppendingPathComponent:[(name.length ? name : @"Audio") stringByAppendingPathExtension:ext]];
        BOOL ok = tmp && [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:&err]
                      && [NSFileManager.defaultManager moveItemAtURL:tmp toURL:file error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) {
                IGTLog(@"audio download failed: %@", err);
                IGTToast(@"Audio download failed");
                IGTVibrate(2);
                return;
            }
            IGTVibrate(1);
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
            share.completionWithItemsHandler = ^(UIActivityType type, BOOL done, NSArray *items, NSError *e) {
                [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
            };
            UIViewController *top = IGTTopViewController();
            share.popoverPresentationController.sourceView = top.view;
            [top presentViewController:share animated:YES completion:nil];
        });
    }] resume];
}
