// Keychain fix for sideloading: Instagram saves its login with Meta's keychain access group, which a
// re-signed app isn't entitled to, so the save fails and you're logged out on every launch.
// Dropping kSecAttrAccessGroup stores items in this app's own default group instead.
// Installed twice on purpose: dyld interposing (__DATA,__interpose), which iOS honors only for some
// signing setups, and IGTRebindSymbols, which rewrites Instagram's own call slots and works regardless.
#import "IGT.h"
#import <Security/Security.h>

static BOOL IGTKeychainFixOn(void) {
    // Read directly (not IGTFlag): keychain calls can come before settings register their defaults.
    id v = [NSUserDefaults.standardUserDefaults objectForKey:@"igg.keychainFix"];
    return v ? [v boolValue] : YES;
}

// Copy of `dict` without kSecAttrAccessGroup (+1), or NULL when there's nothing to strip.
static CFDictionaryRef IGTStripGroup(CFDictionaryRef dict) {
    if (!dict || !IGTKeychainFixOn() || !CFDictionaryContainsKey(dict, kSecAttrAccessGroup)) return NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IGTLog(@"keychain fix active"); });
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, dict);
    CFDictionaryRemoveValue(copy, kSecAttrAccessGroup);
    return copy;
}

// Log each unexpected keychain failure once per operation and status, so a still-failing login shows
// where it breaks. -25300 (not found) and -25299 (already exists) are normal and not logged.
static OSStatus IGTNote(const char *op, OSStatus status) {
    if (status == errSecSuccess || status == errSecItemNotFound || status == errSecDuplicateItem) return status;
    static NSMutableSet *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSMutableSet set]; });
    NSString *key = [NSString stringWithFormat:@"%s %d", op, (int)status];
    @synchronized (seen) {
        if ([seen containsObject:key]) return status;
        [seen addObject:key];
    }
    IGTLog(@"keychain %s failed: %d", op, (int)status);
    return status;
}

static OSStatus IGTSecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    CFDictionaryRef fixed = IGTStripGroup(attributes);
    OSStatus status = IGTNote("add", SecItemAdd(fixed ?: attributes, result));
    if (fixed) CFRelease(fixed);
    return status;
}

static OSStatus IGTSecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    CFDictionaryRef fixed = IGTStripGroup(query);
    OSStatus status = IGTNote("read", SecItemCopyMatching(fixed ?: query, result));
    if (fixed) CFRelease(fixed);
    return status;
}

static OSStatus IGTSecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributes) {
    CFDictionaryRef fixedQuery = IGTStripGroup(query), fixedAttributes = IGTStripGroup(attributes);
    OSStatus status = IGTNote("update", SecItemUpdate(fixedQuery ?: query, fixedAttributes ?: attributes));
    if (fixedQuery) CFRelease(fixedQuery);
    if (fixedAttributes) CFRelease(fixedAttributes);
    return status;
}

static OSStatus IGTSecItemDelete(CFDictionaryRef query) {
    CFDictionaryRef fixed = IGTStripGroup(query);
    OSStatus status = IGTNote("delete", SecItemDelete(fixed ?: query));
    if (fixed) CFRelease(fixed);
    return status;
}

// Public in macOS Security, exported (but without headers) on iOS.
typedef struct __SecTask *SecTaskRef;
extern "C" SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern "C" CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

// Log what the re-signed app may share with its extensions (notifications need a shared keychain group or app group).
static void IGTLogSigning(void) {
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in @[ @"application-identifier", @"keychain-access-groups", @"com.apple.security.application-groups" ]) {
        id value = CFBridgingRelease(SecTaskCopyValueForEntitlement(task, (__bridge CFStringRef)key, NULL));
        [parts addObject:[NSString stringWithFormat:@"%@=%@", key, [value isKindOfClass:NSArray.class] ? [value componentsJoinedByString:@","] : value]];
    }
    CFRelease(task);
    IGTLog(@"signing: %@", [parts componentsJoinedByString:@" "]);
}

__attribute__((constructor)) static void IGTKeychainInit(void) {
    static const IGTRebinding rebindings[] = {
        { "SecItemAdd", (void *)IGTSecItemAdd },
        { "SecItemCopyMatching", (void *)IGTSecItemCopyMatching },
        { "SecItemUpdate", (void *)IGTSecItemUpdate },
        { "SecItemDelete", (void *)IGTSecItemDelete },
    };
    IGTRebindSymbols(rebindings, 4);
    IGTLogSigning();
}

// dyld rebinds every other image's calls to these functions; calls from this file still reach the originals.
__attribute__((used)) static const struct { const void *replacement, *original; } kInterposers[]
    __attribute__((section("__DATA,__interpose"))) = {
    { (const void *)IGTSecItemAdd, (const void *)SecItemAdd },
    { (const void *)IGTSecItemCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)IGTSecItemUpdate, (const void *)SecItemUpdate },
    { (const void *)IGTSecItemDelete, (const void *)SecItemDelete },
};
