// Filters: hide home-feed posts by AI label, paid partnership, date, type, words, accounts and counts,
// and hide seen or muted people from the stories bar. Settings in Pages/Filters.mm.
#import "IGT.h"
#import <objc/message.h>

@interface IGMainFeedListAdapterDataSource : NSObject @end
@interface IGStoryTrayModelsListBuilder : NSObject @end

static id IGTGet(id o, SEL sel) {
    if (![o respondsToSelector:sel] || [o methodSignatureForSelector:sel].methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, sel);
}

// Feed objects are IGMedia, or wrappers exposing one through -media / -model.
static id IGTFilterMedia(id o) {
    Class media = objc_getClass("IGMedia");
    if (!media) return nil;
    for (int i = 0; i < 3 && o; i++) {
        if ([o isKindOfClass:media]) return o;
        o = IGTGet(o, @selector(media)) ?: IGTGet(o, @selector(model));
    }
    return nil;
}

NSArray<NSString *> *IGTFilterList(NSString *key) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *s in [IGTString(key) componentsSeparatedByString:@"\n"]) {
        NSString *t = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (t.length) [out addObject:t];
    }
    return out;
}

// "Shown by Instagram as AI info": a label text, or a detection method other than none.
static BOOL IGTIsAILabeled(id m) {
    id info = IGTGet(m, @selector(aiLabelInfo));
    id label = IGTGet(info, @selector(attributionLabelText));
    if ([label isKindOfClass:NSString.class] && [label length]) return YES;
    id method = IGTGet(m, @selector(genAiDetectionMethod)) ?: IGTGet(info, @selector(genAiDetectionMethod));
    id value = IGTGet(method, @selector(detectionMethod)) ?: method;
    if ([value isKindOfClass:NSString.class])
        return [value length] && ![value isEqualToString:@"0"] && [value caseInsensitiveCompare:@"none"] != NSOrderedSame;
    return [value isKindOfClass:NSNumber.class] && [value integerValue] > 0;
}

static BOOL IGTIsPaidPartnership(id m) {
    id paid = IGTGet(m, @selector(isPaidPartnership));
    if ([paid isKindOfClass:NSNumber.class] && [paid boolValue]) return YES;
    id tags = IGTGet(m, @selector(sponsorTags));
    return [tags isKindOfClass:NSArray.class] && [tags count];
}

// Threshold choices look like "<1000" (hide fewer) or ">100000" (hide more).
static BOOL IGTFailsThreshold(id count, NSString *rule) {
    if (rule.length < 2 || ![count isKindOfClass:NSNumber.class]) return NO;
    long long n = [count longLongValue], limit = [rule substringFromIndex:1].longLongValue;
    return [rule hasPrefix:@"<"] ? n < limit : n > limit;
}

static NSString *IGTHideReason(id m) {
    if (IGTFlag(@"filterFeedAI") && IGTIsAILabeled(m)) return @"AI label";
    if (IGTFlag(@"filterFeedPaid") && IGTIsPaidPartnership(m)) return @"paid partnership";

    NSInteger days = IGTString(@"filterFeedDate").integerValue;
    id taken = IGTGet(m, @selector(takenAtDate));
    if (days > 0 && [taken isKindOfClass:NSDate.class] && -[taken timeIntervalSinceNow] > days * 86400.0) return @"date";

    NSInteger type = [m respondsToSelector:@selector(mediaTypeEnum)] ? ((NSInteger (*)(id, SEL))objc_msgSend)(m, @selector(mediaTypeEnum)) : 0;
    BOOL reel = [m respondsToSelector:@selector(isClipsMedia)] && ((BOOL (*)(id, SEL))objc_msgSend)(m, @selector(isClipsMedia));
    if (reel ? IGTFlag(@"filterFeedReels")
        : type == 8 ? IGTFlag(@"filterFeedCarousels") : type == 2 ? IGTFlag(@"filterFeedVideos") : type == 1 && IGTFlag(@"filterFeedPhotos"))
        return @"content type";

    NSString *user = IGTGet(IGTGet(m, @selector(user)), @selector(username));
    for (NSString *name in IGTFilterList(@"filterFeedAccounts"))
        if ([user isKindOfClass:NSString.class] && [[name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"@"]]
                caseInsensitiveCompare:user] == NSOrderedSame) return @"hidden account";
    NSArray *words = IGTFilterList(@"filterFeedWords");
    NSString *caption = words.count ? IGTGet(IGTGet(m, @selector(computedCaption)), @selector(text)) : nil;
    if ([caption isKindOfClass:NSString.class])
        for (NSString *w in words) if ([caption localizedCaseInsensitiveContainsString:w]) return @"hidden word";

    if (IGTFailsThreshold(IGTGet(m, @selector(likeCount)), IGTString(@"filterFeedLikes"))) return @"likes";
    if (IGTFailsThreshold(IGTGet(m, @selector(commentCount)), IGTString(@"filterFeedComments"))) return @"comments";
    if (IGTFailsThreshold(IGTGet(m, @selector(reshareCount)), IGTString(@"filterFeedShares"))) return @"shares";
    return nil;
}

%group FeedFilters
%hook IGMainFeedListAdapterDataSource
- (NSArray *)objectsForListAdapter:(id)adapter {
    NSArray *objects = %orig;
    if (!IGTFlag(@"feedFilters") || ![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, NSDictionary *b) {
        id media = IGTFilterMedia(o);
        NSString *reason = media ? IGTHideReason(media) : nil;
        if (reason && IGTFlag(@"debugLogging")) IGTLog(@"filters: hid a feed post (%@)", reason);
        return !reason;
    }]];
}
%end
%end

// Every tray rebuild goes through here; the viewer swipes through the same list.
static NSArray *IGTFilterTray(NSArray *models) {
    if (!IGTFlag(@"storyFilters") || ![models isKindOfClass:NSArray.class]) return models;
    BOOL seen = IGTFlag(@"filterStorySeen"), muted = IGTFlag(@"filterStoryMuted");
    if (!seen && !muted) return models;
    return [models filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id vm, NSDictionary *b) {
        if (![vm respondsToSelector:@selector(isReelSeen)] || ![vm respondsToSelector:@selector(isMuted)]) return YES;
        if ([vm respondsToSelector:@selector(isCurrentUserReel)] && ((BOOL (*)(id, SEL))objc_msgSend)(vm, @selector(isCurrentUserReel))) return YES;
        if (seen && ((BOOL (*)(id, SEL))objc_msgSend)(vm, @selector(isReelSeen))) return NO;
        if (muted && ((BOOL (*)(id, SEL))objc_msgSend)(vm, @selector(isMuted))) return NO;
        return YES;
    }]];
}

%group StoryFilters
%hook IGStoryTrayModelsListBuilder
- (NSArray *)sortedViewModels:(NSArray *)models highlightsCanAppearAtEndOfTray:(BOOL)highlights refreshType:(NSInteger)type {
    return IGTFilterTray(%orig);
}
- (NSArray *)sortedViewModelsForStoriesInFeedUnit:(NSArray *)models {
    return IGTFilterTray(%orig);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGMainFeedListAdapterDataSource"), @selector(objectsForListAdapter:), @"feed filters"))
        %init(FeedFilters);
    Class builder = objc_getClass("IGStoryTrayModelsListBuilder");
    if (IGTCanHook(builder, @selector(sortedViewModels:highlightsCanAppearAtEndOfTray:refreshType:), @"story filters")
        && IGTCanHook(builder, @selector(sortedViewModelsForStoriesInFeedUnit:), @"story filters"))
        %init(StoryFilters);
}
