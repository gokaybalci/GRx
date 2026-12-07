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

static NSArray *IGTItems(id<IGTMediaLike> media) {
    id items = [media respondsToSelector:@selector(items)] ? media.items : nil;
    return ([items isKindOfClass:NSArray.class] && [items count]) ? items : @[media];
}

static id IGTVideoOf(id<IGTMediaLike> m) {
    if ([m respondsToSelector:@selector(videoVersions)]) return m; // a bare IGVideo (458 reels)
    return [m respondsToSelector:@selector(video)] ? m.video : nil;
}

// One URL per photo/video; a carousel yields all of its items. Videos take the highest version, or
// the middle one when `medium`; with no versions, the URL Instagram picked for the current network.
static NSArray<NSDictionary *> *IGTMediaURLs(id<IGTMediaLike> media, BOOL medium) {
    NSMutableArray *out = [NSMutableArray array];
    for (id<IGTMediaLike> m in IGTItems(media)) {
        id video = IGTVideoOf(m);
        if (video) {
            NSArray *versions = IGTVideoVersions(video);
            NSURL *u = versions.count ? versions[medium ? versions.count / 2 : 0][@"url"] : nil;
            if (!u && [video respondsToSelector:@selector(videoURLForCurrentNetworkConditions)])
                u = IGTAsURL([video videoURLForCurrentNetworkConditions]);
            if (u) { [out addObject:@{ @"url": u, @"video": @YES }]; continue; }
        }
        id photo = [m respondsToSelector:@selector(photo)] ? m.photo : nil;
        if (photo && [photo respondsToSelector:@selector(imageURLForWidth:)]) {
            NSURL *u = IGTAsURL([photo imageURLForWidth:10000]); // largest available candidate
            if (u) [out addObject:@{ @"url": u, @"video": @NO }];
        }
    }
    return out;
}

static void IGTSaveFile(NSURL *file, BOOL isVideo, void (^done)(BOOL ok)) {
    [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
        if (isVideo) [PHAssetCreationRequest creationRequestForAssetFromVideoAtFileURL:file];
        else [PHAssetCreationRequest creationRequestForAssetFromImageAtFileURL:file];
    } completionHandler:^(BOOL ok, NSError *err) {
        if (!ok) IGTLog(@"save failed: %@", err);
        [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        done(ok);
    }];
}

static void IGTDownloadTargets(NSArray<NSDictionary *> *targets, id media) {
    if (!targets.count) {
        IGTLog(@"no downloadable URL on %@", [media class]);
        IGTToast(@"Nothing to download");
        return;
    }
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            dispatch_async(dispatch_get_main_queue(), ^{ IGTToast(@"Allow Photos access to save"); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ IGTToast(@"Downloading…"); });
        dispatch_group_t group = dispatch_group_create();
        __block NSInteger saved = 0; // only touched on the main queue
        for (NSDictionary *t in targets) {
            BOOL isVideo = [t[@"video"] boolValue];
            dispatch_group_enter(group);
            [[NSURLSession.sharedSession downloadTaskWithURL:t[@"url"] completionHandler:^(NSURL *tmp, NSURLResponse *r, NSError *err) {
                if (!tmp) {
                    IGTLog(@"download failed: %@", err);
                    dispatch_group_leave(group);
                    return;
                }
                // The temp file is deleted when this block returns, so move it first; Photos needs the extension.
                NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                    [NSUUID.UUID.UUIDString stringByAppendingPathExtension:isVideo ? @"mp4" : @"jpg"]];
                if (![NSFileManager.defaultManager moveItemAtURL:tmp toURL:file error:&err]) {
                    IGTLog(@"move failed: %@", err);
                    dispatch_group_leave(group);
                    return;
                }
                IGTSaveFile(file, isVideo, ^(BOOL ok) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (ok) saved++;
                        dispatch_group_leave(group);
                    });
                });
            }] resume];
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            IGTToast(saved == (NSInteger)targets.count
                ? [NSString stringWithFormat:@"Saved %ld to Photos", (long)saved]
                : [NSString stringWithFormat:@"Saved %ld of %lu", (long)saved, (unsigned long)targets.count]);
        });
    }];
}

// Videos with more than one quality ask first (Best quality / Smaller file); everything else downloads at once.
void IGTDownloadMedia(id media) {
    NSArray *versions = nil;
    for (id m in media ? IGTItems(media) : @[]) {
        versions = IGTVideoOf(m) ? IGTVideoVersions(IGTVideoOf(m)) : nil;
        if (versions.count) break;
    }
    UIViewController *top = IGTTopViewController();
    if (versions.count < 2 || !top) {
        IGTDownloadTargets(media ? IGTMediaURLs(media, NO) : @[], media);
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *choices = @[ @[@"Best quality", @0], @[@"Smaller file", @(versions.count / 2)] ];
    for (NSArray *c in choices) {
        BOOL medium = [c[1] integerValue] != 0;
        [sheet addAction:[UIAlertAction actionWithTitle:c[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            IGTDownloadTargets(IGTMediaURLs(media, medium), media);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = top.view; // required on iPad
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 0, 0);
    [top presentViewController:sheet animated:YES completion:nil];
}
