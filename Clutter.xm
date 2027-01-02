// Clutter (Ads & Clutter page): cards between stories, suggested stories, reels buttons, promo banners, Meta AI.
#import "IGT.h"

@interface IGStoryViewerViewController : UIViewController @end
@interface IGStoryDataController : NSObject @end
@interface IGStoryViewerDataStore : NSObject @end
@interface IGSundialViewerUFIViewModel : NSObject @end
@interface IGSundialFeedNetworkSource : NSObject @end
@interface IGSundialUnconnectedFeedNetworkSource : NSObject @end
@interface IGSundialNetegoItem : NSObject @end
@interface IGSundialMidCardModel : NSObject @end
@interface IGExploreListKitDataSource : NSObject @end
@interface IGSearchBarSectionController : NSObject @end
@interface IGSearchBarWithFilterButtonController : NSObject @end
@interface IGScopedDefaults : NSObject @end
@interface IGQuickSnapClippingHostView : UIView @end
@interface IGStoryMusicMidcardViewController : NSObject @end
@interface IGRepostsNUXDialogController : NSObject @end

static BOOL IGTClassHas(id o, NSString *part) {
    return o && [NSStringFromClass([o class]) rangeOfString:part].location != NSNotFound;
}

#pragma mark - Stories

// Cards Instagram puts between stories ("netego": suggested accounts, prompts, Meta AI...) are their own story items.
%group StoryCards
%hook IGStoryViewerViewController
- (void)updateFocusedModelItem:(id)item {
    %orig;
    id media = [item respondsToSelector:@selector(media)] ? [item media] : nil;
    BOOL music = IGTClassHas(item, @"MusicMidcard") || IGTClassHas(media, @"MusicMidcard"); // a backup for StoryMusic below
    if (!music && !IGTClassHas(item, @"Netego") && !IGTClassHas(media, @"Netego")) return;
    BOOL metaAI = IGTClassHas(item, @"MetaAI") || IGTClassHas(media, @"MetaAI");
    if (!IGTFlag(music ? @"hideStoryMusic" : metaAI ? @"hideMetaAIStories" : @"hideStoryNetego")) return;
    IGTLog(@"skipping story card %@", [item class]);
    __weak id weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [(id<IGTMediaLike>)weakSelf advancePastLastItemWithNavigationAction:0]; });
}
%end
%end

// The full-screen "Recent Stories / View Stories" card, put before a batch of friends' unseen stories. Instagram builds
// it in Swift from several places, but every story list goes through this store (RyukGram hooks the same two methods).
static NSArray *IGTWithoutChainingCards(NSArray *models) {
    if (!IGTFlag(@"hideStoryNetego") || ![models isKindOfClass:NSArray.class]) return models;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:models.count];
    for (id model in models) {
        id items = IGTObjGetter(model, @selector(items)), pk = IGTObjGetter(model, @selector(reelPK));
        id first = [items isKindOfClass:NSArray.class] ? [items firstObject] : nil;
        // The reel is "connected_story_chaining_midcard", its one item an IGStoryChainingMidcardItem.
        BOOL card = IGTClassHas(first, @"ChainingMidcard")
            || ([pk isKindOfClass:NSString.class] && [pk hasSuffix:@"story_chaining_midcard"]);
        if (!card) [kept addObject:model];
    }
    if (!kept.count || kept.count == models.count) return models; // never hand the viewer an empty list
    IGTLog(@"removed the Recent Stories card");
    return kept;
}

%group StoryChainingCard
%hook IGStoryViewerDataStore
- (void)replaceModelItems:(NSArray *)models { %orig(IGTWithoutChainingCards(models)); }
- (void)replaceModelItems:(NSArray *)models maxCount:(NSInteger)max { %orig(IGTWithoutChainingCards(models), max); }
%end
%end

// "Share what's on repeat to your story": the music card is spliced into the story list here (Regram hooks the same
// method). Only a result that is exactly one longer is taken as the card, so anything else Instagram does here stays.
%group StoryMusic
%hook IGStoryMusicMidcardViewController
- (id)storyViewerModelsWithIndex:(NSInteger)index allViewModels:(id)all musicMidcardModel:(id)model {
    id r = %orig;
    if (!IGTFlag(@"hideStoryMusic") || ![r isKindOfClass:NSArray.class] || ![all isKindOfClass:NSArray.class]) return r;
    return [r count] == [all count] + 1 ? all : r;
}
%end
%end

// Not fetching leaves these cards empty, the state Instagram shows before its fetch finishes.
%group StoryData
%hook IGStoryDataController
- (void)fetchSUMidcardIfNeeded {
    if (!IGTFlag(@"hideStorySuggestedUsers")) %orig;
}
- (void)refetchTrendingMidcardIfNeeded {
    if (!IGTFlag(@"hideStoryTrending")) %orig;
}
- (id)injectedTrayReels {
    id r = %orig;
    return IGTFlag(@"hideStoryInjected") && [r isKindOfClass:NSArray.class] ? @[] : r;
}
- (id)injectedTrayReelPKs {
    id r = %orig;
    if (!IGTFlag(@"hideStoryInjected")) return r;
    if ([r isKindOfClass:NSArray.class]) return @[];
    if ([r isKindOfClass:NSSet.class]) return [NSSet set];
    if ([r isKindOfClass:NSOrderedSet.class]) return [NSOrderedSet orderedSet];
    return r;
}
%end
%end

#pragma mark - Reels

%group ReelsButtons
%hook IGSundialViewerUFIViewModel
- (id)initWithMediaId:(id)mediaId likeCount:(NSInteger)likes hiddenLikesVariant:(id)hidden isCommentButtonHidden:(BOOL)noComments
         commentCount:(NSInteger)comments repostCount:(NSInteger)reposts reshareCount:(NSInteger)reshares saveCount:(NSInteger)saves
           audioAsset:(id)audio isMultiTrackAudio:(BOOL)multiTrack isTrendingAudio:(BOOL)trending isAudioAttributionUFIHidden:(BOOL)noAudio
                  edr:(BOOL)edr mediaAccess:(id)media shouldShowRepostButton:(BOOL)repost shouldShowVisualSearchButton:(BOOL)visualSearch
   shouldShowAdButton:(BOOL)adButton sponsoredLabelText:(id)label sponsoredPostInfo:(id)info isMoreOptionsButtonHidden:(BOOL)noMore {
    if (IGTFlag(@"hideReelsRepost")) repost = NO;
    if (IGTFlag(@"hideReelsVisualSearch")) visualSearch = NO;
    return %orig(mediaId, likes, hidden, noComments, comments, reposts, reshares, saves, audio, multiTrack, trending, noAudio,
                 edr, media, repost, visualSearch, adButton, label, info, noMore);
}
%end
%end

%group ReelsUpsell
%hook IGSundialFeedNetworkSource
- (BOOL)shouldRenderUpsell { return IGTFlag(@"hideReelsUpsell") ? NO : %orig; }
%end
%hook IGSundialUnconnectedFeedNetworkSource
- (BOOL)shouldRenderUpsell { return IGTFlag(@"hideReelsUpsell") ? NO : %orig; }
%end
%end

%group ReelsSurveys
%hook IGSundialNetegoItem
- (BOOL)isEligibleForSurvey { return IGTFlag(@"hideSurveys") ? NO : %orig; }
%end
%hook IGSundialMidCardModel
- (BOOL)isEligibleForSurvey { return IGTFlag(@"hideSurveys") ? NO : %orig; }
%end
%end

#pragma mark - Explore

%group ExploreBanner
%hook IGExploreListKitDataSource
- (void)updateQPMegaphonePresenter:(id)presenter megaphone:(id)megaphone {
    if (!IGTFlag(@"hideExploreMegaphone")) %orig;
}
%end
%end

#pragma mark - Meta AI

%group MetaAISearch
%hook IGSearchBarSectionController
- (BOOL)shouldShowMetaAiForLeftIcon { return IGTFlag(@"hideMetaAISearch") ? NO : %orig; }
%end
%hook IGSearchBarWithFilterButtonController
- (BOOL)shouldShowMetaAiForLeftIcon { return IGTFlag(@"hideMetaAISearch") ? NO : %orig; }
%end
%end

#pragma mark - Chats

// 458: the Swift inbox asks sessionUserDefaults (IGUserDefaults : IGScopedDefaults) whether its intro sheets
// ("Introducing the Instagram map", "Introducing instants") were seen; they kept coming back each visit.
static NSSet *IGTInboxIntroKeys(void) {
    static NSSet *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = [NSSet setWithObjects:@"friends_map_awareness_dialog_seen_key",
                @"kIGQuickSnapWalkthroughNuxDirectDialogSeenKey", @"msh_quicksnap_consumption_nux_seen",
                // "Never miss an update with channels" on joining a channel; names read from 458, values unverified on device
                @"kIGDirectHasSeenBroadcastChatJoinNUX", @"kIGDirectHasSeenSubscriberSocialChannelJoinNUX", nil];
    });
    return keys;
}

%group InboxIntros
%hook IGScopedDefaults
- (BOOL)boolForKey:(NSString *)key {
    if ([IGTInboxIntroKeys() containsObject:key] && IGTFlag(@"hideInboxIntros")) return YES;
    return %orig;
}
// Share sheet notes shown while their impression count is low (no reference tweak hides them; keys verified in 458's
// FBSharedFramework): the "press and hold on a group chat" tip, and "Links you share are unique to you…" (shown while < 3).
- (NSInteger)integerForKey:(NSString *)key {
    if (([key isEqualToString:@"kIGDirectSharesheetRevealGroupMembersNuxKey"] || [key isEqualToString:@"direct-share-sheet-link-disclosure-seen-count"])
        && IGTFlag(@"hideInboxIntros")) return MAX(%orig, 1000); // past any limit, far from overflow if Swift adds to it
    return %orig;
}
%end
%end

// "You reposted this reel" after a repost: the caller (458, 0x10c874f70) shows the sheet only if this returns YES and
// otherwise just returns; the repost is already done. Its seen key didn't stick, so it came back every launch.
// None of Sparkle/RyukGram/Regram hide it.
%group RepostIntro
%hook IGRepostsNUXDialogController
- (BOOL)canShowProductionNUXWithUserSession:(id)session { return NO; } // always: not a setting
%end
%end

// The Instants corner stack floating at the side of the chats list lives in this host view (458).
%group InstantsStack
%hook IGQuickSnapClippingHostView
- (void)layoutSubviews {
    %orig;
    if (IGTFlag(@"hideInstantsStack")) ((UIView *)self).hidden = YES;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return IGTFlag(@"hideInstantsStack") ? NO : %orig; }
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class viewer = objc_getClass("IGStoryViewerViewController");
    if (IGTCanHook(viewer, @selector(updateFocusedModelItem:), @"story cards")
        && IGTCanHook(viewer, @selector(advancePastLastItemWithNavigationAction:), @"story cards")) %init(StoryCards);
    Class store = objc_getClass("IGStoryViewerDataStore");
    if (IGTCanHook(store, @selector(replaceModelItems:), @"Recent Stories card")
        && IGTCanHook(store, @selector(replaceModelItems:maxCount:), @"Recent Stories card")) %init(StoryChainingCard);
    Class music = objc_getClass("_TtC34IGStoryMusicMidcardViewControllers33IGStoryMusicMidcardViewController");
    if (IGTCanHook(music, @selector(storyViewerModelsWithIndex:allViewModels:musicMidcardModel:), @"story music card"))
        %init(StoryMusic, IGStoryMusicMidcardViewController = music);
    Class data = objc_getClass("IGStoryDataController");
    if (IGTCanHook(data, @selector(fetchSUMidcardIfNeeded), @"story suggested accounts")
        && IGTCanHook(data, @selector(refetchTrendingMidcardIfNeeded), @"story trending prompts")
        && IGTCanHook(data, @selector(injectedTrayReels), @"suggested stories in tray")
        && IGTCanHook(data, @selector(injectedTrayReelPKs), @"suggested stories in tray")) %init(StoryData);
    if (IGTCanHook(objc_getClass("IGSundialViewerUFIViewModel"),
                   @selector(initWithMediaId:likeCount:hiddenLikesVariant:isCommentButtonHidden:commentCount:repostCount:reshareCount:saveCount:audioAsset:isMultiTrackAudio:isTrendingAudio:isAudioAttributionUFIHidden:edr:mediaAccess:shouldShowRepostButton:shouldShowVisualSearchButton:shouldShowAdButton:sponsoredLabelText:sponsoredPostInfo:isMoreOptionsButtonHidden:),
                   @"reels buttons")) %init(ReelsButtons);
    if (IGTCanHook(objc_getClass("IGSundialFeedNetworkSource"), @selector(shouldRenderUpsell), @"reels promo cards")
        && IGTCanHook(objc_getClass("IGSundialUnconnectedFeedNetworkSource"), @selector(shouldRenderUpsell), @"reels promo cards"))
        %init(ReelsUpsell);
    if (IGTCanHook(objc_getClass("IGSundialNetegoItem"), @selector(isEligibleForSurvey), @"reels surveys")
        && IGTCanHook(objc_getClass("IGSundialMidCardModel"), @selector(isEligibleForSurvey), @"reels surveys"))
        %init(ReelsSurveys);
    Class explore = objc_getClass("_TtC28IGExploreViewControllerSwift26IGExploreListKitDataSource");
    if (IGTCanHook(explore, @selector(updateQPMegaphonePresenter:megaphone:), @"Explore banner"))
        %init(ExploreBanner, IGExploreListKitDataSource = explore);
    if (IGTCanHook(objc_getClass("IGSearchBarSectionController"), @selector(shouldShowMetaAiForLeftIcon), @"Meta AI search")
        && IGTCanHook(objc_getClass("IGSearchBarWithFilterButtonController"), @selector(shouldShowMetaAiForLeftIcon), @"Meta AI search"))
        %init(MetaAISearch);
    if (IGTCanHook(objc_getClass("IGScopedDefaults"), @selector(boolForKey:), @"inbox intro sheets")
        && IGTCanHook(objc_getClass("IGScopedDefaults"), @selector(integerForKey:), @"share sheet tip")) %init(InboxIntros);
    Class repostNUX = objc_getClass("_TtC17IGRepostsSharedUI28IGRepostsNUXDialogController");
    if (IGTCanHook(repostNUX, @selector(canShowProductionNUXWithUserSession:), @"repost intro"))
        %init(RepostIntro, IGRepostsNUXDialogController = repostNUX);
    Class stack = objc_getClass("_TtC40IGQuickSnapCornerStackCardHostController27IGQuickSnapClippingHostView");
    if (IGTCanHook(stack, @selector(layoutSubviews), @"Instants corner stack")
        && IGTCanHook(stack, @selector(pointInside:withEvent:), @"Instants corner stack"))
        %init(InstantsStack, IGQuickSnapClippingHostView = stack);
}
