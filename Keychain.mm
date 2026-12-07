// Keychain fix for sideloading: Instagram saves its login with Meta's keychain access group, which a
// re-signed app isn't entitled to, so the save fails and you're logged out on every launch.
// Dropping kSecAttrAccessGroup stores items in this app's own default group instead.
// Installed with dyld interposing (__DATA,__interpose): no hooking library needed.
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

static OSStatus IGTSecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    CFDictionaryRef fixed = IGTStripGroup(attributes);
    OSStatus status = SecItemAdd(fixed ?: attributes, result);
    if (fixed) CFRelease(fixed);
    return status;
}

static OSStatus IGTSecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    CFDictionaryRef fixed = IGTStripGroup(query);
    OSStatus status = SecItemCopyMatching(fixed ?: query, result);
    if (fixed) CFRelease(fixed);
    return status;
}

static OSStatus IGTSecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributes) {
    CFDictionaryRef fixedQuery = IGTStripGroup(query), fixedAttributes = IGTStripGroup(attributes);
    OSStatus status = SecItemUpdate(fixedQuery ?: query, fixedAttributes ?: attributes);
    if (fixedQuery) CFRelease(fixedQuery);
    if (fixedAttributes) CFRelease(fixedAttributes);
    return status;
}

static OSStatus IGTSecItemDelete(CFDictionaryRef query) {
    CFDictionaryRef fixed = IGTStripGroup(query);
    OSStatus status = SecItemDelete(fixed ?: query);
    if (fixed) CFRelease(fixed);
    return status;
}

// dyld rebinds every other image's calls to these functions; calls from this file still reach the originals.
__attribute__((used)) static const struct { const void *replacement, *original; } kInterposers[]
    __attribute__((section("__DATA,__interpose"))) = {
    { (const void *)IGTSecItemAdd, (const void *)SecItemAdd },
    { (const void *)IGTSecItemCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)IGTSecItemUpdate, (const void *)SecItemUpdate },
    { (const void *)IGTSecItemDelete, (const void *)SecItemDelete },
};
