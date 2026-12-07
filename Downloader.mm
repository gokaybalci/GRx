#import "IGT.h"
#import <Photos/Photos.h>

static NSURL *IGTAsURL(id v) {
    if ([v isKindOfClass:NSURL.class]) return v;
    if ([v isKindOfClass:NSString.class]) return [NSURL URLWithString:v];
    return nil;
}

// One URL per photo/video; a carousel yields all of its items.
// shortcut: videos use the URL Instagram picked for current network conditions, not always the
// highest quality; upgrade by choosing from -allVideoURLs once its element type is confirmed on device.
static NSArray<NSDictionary *> *IGTMediaURLs(id<IGTMediaLike> media) {
    NSMutableArray *out = [NSMutableArray array];
    id items = [media respondsToSelector:@selector(items)] ? media.items : nil;
    NSArray *list = ([items isKindOfClass:NSArray.class] && [items count]) ? items : @[media];
    for (id<IGTMediaLike> m in list) {
        id video = [m respondsToSelector:@selector(video)] ? m.video : nil;
        if (video && [video respondsToSelector:@selector(videoURLForCurrentNetworkConditions)]) {
            NSURL *u = IGTAsURL([video videoURLForCurrentNetworkConditions]);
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

void IGTDownloadMedia(id media) {
    NSArray<NSDictionary *> *targets = media ? IGTMediaURLs(media) : @[];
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
