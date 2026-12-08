// One-time move from the IGG name to GRx, so an update keeps settings, the login and saved data:
// "igg.*" settings keys, "igg.group.*" defaults suites (app-group fix), and IGG-* files and folders.
// Runs before every other constructor (priority 101), in the app and in the notification extension.
#import "IGT.h"

static void IGTMoveItem(NSURL *from, NSURL *to) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:from.path]) return;
    NSNumber *isDir;
    [from getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
    if (![fm fileExistsAtPath:to.path]) {
        NSError *err;
        if (![fm moveItemAtURL:from toURL:to error:&err]) NSLog(@"[GRx] rename %@ failed: %@", from.lastPathComponent, err);
        return;
    }
    // Both exist (e.g. the extension already started the new folder): merge, never overwrite.
    if (isDir.boolValue)
        for (NSString *name in [fm contentsOfDirectoryAtPath:from.path error:nil])
            IGTMoveItem([from URLByAppendingPathComponent:name], [to URLByAppendingPathComponent:name]);
    [fm removeItemAtURL:from error:nil];
}

static void IGTMoveFiles(NSURL *dir) {
    if (!dir) return;
    for (NSString *name in @[@"IGG-AppGroups", @"IGG-Fonts", @"IGG-follows.json", @"IGG-stories"])
        IGTMoveItem([dir URLByAppendingPathComponent:name],
                    [dir URLByAppendingPathComponent:[@"GRx" stringByAppendingString:[name substringFromIndex:3]]]);
    [NSFileManager.defaultManager removeItemAtURL:[dir URLByAppendingPathComponent:@"IGG.log"] error:nil];
}

__attribute__((constructor(101))) static void IGTMigrateFromIGG(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([d boolForKey:@"grx.renamedFromIGG"]) return;

    NSDictionary *mine = [d persistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
    for (NSString *key in mine) if ([key hasPrefix:@"igg."]) {
        NSString *renamed = [@"grx." stringByAppendingString:[key substringFromIndex:4]];
        if (![d objectForKey:renamed]) [d setObject:mine[key] forKey:renamed];
        [d removeObjectForKey:key];
    }

    NSURL *library = [fm URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    for (NSString *file in [fm contentsOfDirectoryAtPath:[library URLByAppendingPathComponent:@"Preferences"].path error:nil]) {
        if (![file hasPrefix:@"igg."] || ![file hasSuffix:@".plist"]) continue;
        NSString *old = file.stringByDeletingPathExtension, *renamed = [@"grx." stringByAppendingString:[old substringFromIndex:4]];
        NSDictionary *values = [d persistentDomainForName:old];
        if (values && ![d persistentDomainForName:renamed]) [d setPersistentDomain:values forName:renamed];
        [d removePersistentDomainForName:old];
    }

    IGTMoveFiles(library);
    IGTMoveFiles([fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject);
    NSString *group = IGTSharedAppGroup();
    if (group) IGTMoveFiles([fm containerURLForSecurityApplicationGroupIdentifier:group]);
    [d setBool:YES forKey:@"grx.renamedFromIGG"];
}
