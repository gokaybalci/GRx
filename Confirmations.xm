// Confirmations page: comments, notes, story emoji, DM double-tap, follows, refreshes, tab taps, jump to top.
// Likes/reposts of posts, reels and stories plus calls live in Tweak.xm. Targets found in Instagram 458.0.0.
#import "IGT.h"

@interface IGTCommentThread : NSObject @end
@interface IGTPreviewCommentCell : UIView @end
@interface IGTNoteReplyController : UIViewController @end
@interface IGTNoteReplyComposer : UIViewController @end
@interface IGTNotesTrayRow : NSObject @end
@interface IGTNotesGrid : NSObject @end
@interface IGTNotesTray : NSObject @end
@interface IGTStoryQuickReactions : NSObject @end
@interface IGTDirectMessageSection : NSObject @end
@interface IGTFollowController : NSObject @end
@interface IGTBloksFollowButton : NSObject @end
@interface IGTReelFollowTap : NSObject @end
@interface IGTRefreshControl : UIView @end
@interface IGTHomeTab : UIViewController @end
@interface IGTFeedTab : UIViewController @end
@interface IGTFeedTabObjC : UIViewController @end
@interface IGTReelsTab : UIViewController @end

// An alert that also reports Cancel, so held-back UI can be put back.
static void IGTAsk(NSString *title, NSString *action, void (^done)(BOOL ok)) {
    UIViewController *top = IGTTopViewController();
    if (!top) { done(YES); return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *a) { done(NO); }]];
    [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { done(YES); }]];
    [top presentViewController:alert animated:YES completion:nil];
}

// Runs `go` now, after asking, or never, per a switch key or a choices key ("off"/"ask"/"block").
// Hooks often call each other (outer view controller → inner one); after a Yes, nested ones pass through.
static BOOL gApproved;
static void IGTGate(NSString *key, NSString *title, NSString *action, void (^go)(void)) {
    if (gApproved) { go(); return; }
    NSString *mode = IGTString(key);
    if ([mode isEqualToString:@"block"]) return;
    if (!([mode isEqualToString:@"ask"] || IGTFlag(key))) { go(); return; }
    IGTConfirm(title, action, ^{
        gApproved = YES;
        go();
        gApproved = NO;
    });
}

%group Comments
%hook IGTCommentThread
- (void)commentController:(id)c didTapLikeForComment:(id)comment {
    IGTGate(@"confirmCommentLikes", @"Like / unlike this comment?", @"Confirm", ^{ %orig; });
}
- (void)commentController:(id)c didDoubleTapToLikeComment:(id)comment {
    IGTGate(@"confirmCommentLikes", @"Like this comment?", @"Like", ^{ %orig; });
}
%end
%end

%group PreviewComments
%hook IGTPreviewCommentCell
- (void)_didTapLikeButton {
    IGTGate(@"confirmCommentLikes", @"Like / unlike this comment?", @"Confirm", ^{ %orig; });
}
%end
%end

// The note sheet (tap a note): heart, emoji row, quick reactions and double-tap.
%group NoteSheet
%hook IGTNoteReplyController
- (void)replyToAuthorComposerViewControllerDidTapLikeButtonWithModel:(id)model {
    IGTGate(@"confirmNoteLikes", @"Like / unlike this note?", @"Confirm", ^{ %orig; });
}
- (void)replyToAuthorComposerViewControllerDidTapAmbientLocationLikeButtonOnUser:(id)user isLiked:(BOOL)liked {
    IGTGate(@"confirmNoteLikes", @"Like / unlike this note?", @"Confirm", ^{ %orig; });
}
- (void)replyToAuthorComposerViewControllerDidTapEmoji:(id)emoji reactAnimationSourceView:(id)view {
    IGTGate(@"confirmNoteReactions", @"React to this note?", @"React", ^{ %orig; });
}
- (void)quickReactionsView:(id)v sourceEmojiButton:(id)b didTapEmoji:(id)emoji {
    IGTGate(@"confirmNoteReactions", @"React to this note?", @"React", ^{ %orig; });
}
- (void)emojiSelectionViewController:(id)vc didSelectEmoji:(id)emoji suggestedComment:(id)c atIndex:(NSInteger)i {
    IGTGate(@"confirmNoteReactions", @"React to this note?", @"React", ^{ %orig; });
}
%end
%hook IGTNoteReplyComposer
- (void)sendNoteEmojiReactionThroughDoubleTap {
    IGTGate(@"confirmNoteReactions", @"React to this note?", @"React", ^{ %orig; });
}
%end
%end

// Heart icons on notes in the inbox tray and the notes grid.
%group NoteHearts
%hook IGTNotesTrayRow
- (void)didTapHeartIconForCell:(id)cell isLiked:(BOOL)liked {
    IGTGate(@"confirmNoteLikes", @"Like / unlike this note?", @"Confirm", ^{ %orig; });
}
%end
%hook IGTNotesGrid
- (void)didTapHeartIconForCell:(id)cell isLiked:(BOOL)liked {
    IGTGate(@"confirmNoteLikes", @"Like / unlike this note?", @"Confirm", ^{ %orig; });
}
%end
%hook IGTNotesTray
- (void)consumptionViewController:(id)vc didTapLikeOnAmbientNote:(id)note isLiked:(BOOL)liked {
    IGTGate(@"confirmNoteLikes", @"Like / unlike this note?", @"Confirm", ^{ %orig; });
}
%end
%end

%group StoryEmoji
%hook IGTStoryQuickReactions
- (void)quickReactionsView:(id)v sourceEmojiButton:(id)b didTapEmoji:(id)emoji {
    IGTGate(@"confirmStoryEmoji", @"Send this reaction?", @"Send", ^{ %orig; });
}
%end
%end

%group MessageDoubleTap
%hook IGTDirectMessageSection
- (void)messageCellDidDoubleTap:(id)cell {
    IGTGate(@"confirmMessageDoubleTap", @"React to this message?", @"React", ^{ %orig; });
}
%end
%end

#define IGTFollowGate(go) IGTGate(@"confirmFollows", @"Follow / unfollow this account?", @"Confirm", go)

%group Follows
%hook IGTFollowController
- (void)didPressFollowButtonWith:(id)sender { IGTFollowGate(^{ %orig; }); }
- (void)didPressFollowButtonFromControlEvent { IGTFollowGate(^{ %orig; }); }
%end
%end

%group BloksFollows
%hook IGTBloksFollowButton
- (void)_tapped { IGTFollowGate(^{ %orig; }); }
- (void)_tappedWithUser:(id)user { IGTFollowGate(^{ %orig; }); }
%end
%end

%group ReelFollows
%hook IGTReelFollowTap
+ (void)handleFollowButtonTapWithMediaAccess:(id)a userSession:(id)s interactionCoordinator:(id)i followController:(id)f
    loggingProvider:(id)l cell:(id)c isToastEnabled:(BOOL)t designatedController:(id)d {
    IGTFollowGate(^{ %orig; });
}
+ (void)handleFollowButtonTapWithMediaAccess:(id)a userSession:(id)s interactionCoordinator:(id)i followController:(id)f
    loggingProvider:(id)l cell:(id)c isToastEnabled:(BOOL)t designatedController:(id)d sourceProfileUserID:(id)u {
    IGTFollowGate(^{ %orig; });
}
%end
%end

// Pull to refresh: the feed's and Reels' refresh control decides on release. When the pull is deep
// enough, hold the scroll view where it is (inset grows to cover the pull) and ask; Refresh hands the
// release to Instagram with the pull intact, Cancel lets it spring back without refreshing.
static NSString *IGTRefreshKey(UIScrollView *sv) {
    for (UIResponder *r = sv; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *name = NSStringFromClass(r.class);
        if ([name containsString:@"MainFeedViewController"]) return @"confirmFeedRefresh";
        if ([name isEqualToString:@"IGSundialFeedViewController"]) return @"confirmReelsRefresh";
    }
    return nil;
}

%group Refresh
%hook IGTRefreshControl
- (void)scrollViewDidEndDragging:(UIScrollView *)sv {
    NSString *key = [sv isKindOfClass:UIScrollView.class] ? IGTRefreshKey(sv) : nil;
    // shortcut: 50pt guesses Instagram's trigger distance; check on device if shallow pulls refresh unasked.
    CGFloat pulled = key ? -(sv.contentOffset.y + sv.adjustedContentInset.top) : 0;
    if (!key || !IGTFlag(key) || pulled < 50) { %orig; return; }
    UIEdgeInsets inset = sv.contentInset;
    sv.contentInset = UIEdgeInsetsMake(inset.top + pulled, inset.left, inset.bottom, inset.right);
    IGTAsk([key isEqualToString:@"confirmFeedRefresh"] ? @"Refresh the feed?" : @"Refresh Reels?", @"Refresh", ^(BOOL ok) {
        sv.contentInset = inset;
        if (ok) %orig;
        [sv setContentOffset:CGPointMake(sv.contentOffset.x, -sv.adjustedContentInset.top) animated:YES];
    });
}
%end
%end

// Tapping Home while on Home scrolls up and refreshes; tapping Reels while on Reels loads new reels.
%group HomeTab
%hook IGTHomeTab
- (void)scrollToTopOnTappedTabBar {
    IGTGate(@"homeTabTap", @"Jump to the top and refresh?", @"Go", ^{ %orig; });
}
%end
%end

%group FeedTab
%hook IGTFeedTab
- (void)scrollToTopOnTappedTabBar {
    IGTGate(@"homeTabTap", @"Jump to the top and refresh?", @"Go", ^{ %orig; });
}
%end
%end

%group FeedTabObjC
%hook IGTFeedTabObjC
- (void)scrollToTopOnTappedTabBar {
    IGTGate(@"homeTabTap", @"Jump to the top and refresh?", @"Go", ^{ %orig; });
}
%end
%end

%group ReelsTab
%hook IGTReelsTab
- (void)triggerRefreshFromTabTap {
    IGTGate(@"reelsTabTap", @"Refresh Reels?", @"Refresh", ^{ %orig; });
}
%end
%end

// Status bar tap. UIKit offers it to each scroll view under the tap; claim it once and ask.
static BOOL gAskingTop;
%group ScrollToTop
%hook UIScrollView
- (BOOL)_scrollToTopIfPossible:(BOOL)animated {
    if (!IGTFlag(@"confirmScrollToTop") || self.contentOffset.y <= -self.adjustedContentInset.top + 1) return %orig;
    if (gAskingTop) return YES;
    gAskingTop = YES;
    IGTAsk(@"Jump to the top?", @"Jump", ^(BOOL ok) {
        gAskingTop = NO;
        if (ok) %orig;
    });
    return YES;
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class comments = objc_getClass("IGCommentThreadViewController");
    if (IGTCanHook(comments, @selector(commentController:didTapLikeForComment:), @"comment like confirm")
        && IGTCanHook(comments, @selector(commentController:didDoubleTapToLikeComment:), @"comment double-tap confirm"))
        %init(Comments, IGTCommentThread = comments);
    Class previewComment = objc_getClass("IGFeedItemPreviewCommentCell");
    if (IGTCanHook(previewComment, @selector(_didTapLikeButton), @"preview comment like confirm")) %init(PreviewComments, IGTPreviewCommentCell = previewComment);

    Class noteSheet = objc_getClass("IGDirectReplyToAuthorViewController");
    Class composer = objc_getClass("IGDirectReplyToAuthorComposerViewController");
    if (IGTCanHook(noteSheet, @selector(replyToAuthorComposerViewControllerDidTapLikeButtonWithModel:), @"note like confirm")
        && IGTCanHook(noteSheet, @selector(replyToAuthorComposerViewControllerDidTapAmbientLocationLikeButtonOnUser:isLiked:), @"note location like confirm")
        && IGTCanHook(noteSheet, @selector(replyToAuthorComposerViewControllerDidTapEmoji:reactAnimationSourceView:), @"note emoji confirm")
        && IGTCanHook(noteSheet, @selector(quickReactionsView:sourceEmojiButton:didTapEmoji:), @"note quick reaction confirm")
        && IGTCanHook(noteSheet, @selector(emojiSelectionViewController:didSelectEmoji:suggestedComment:atIndex:), @"note emoji picker confirm")
        && IGTCanHook(composer, @selector(sendNoteEmojiReactionThroughDoubleTap), @"note double-tap confirm"))
        %init(NoteSheet, IGTNoteReplyController = noteSheet, IGTNoteReplyComposer = composer);
    Class row = objc_getClass("_TtC24IGDirectNotesTrayUISwift38IGDirectNotesTrayUserSectionController");
    Class grid = objc_getClass("_TtC26IGDirectFriendAppsCarousel41IGDirectFriendAppsNotesGridViewController");
    Class tray = objc_getClass("_TtC21IGNotesTrayController21IGNotesTrayController");
    if (IGTCanHook(row, @selector(didTapHeartIconForCell:isLiked:), @"note tray heart confirm")
        && IGTCanHook(grid, @selector(didTapHeartIconForCell:isLiked:), @"note grid heart confirm")
        && IGTCanHook(tray, @selector(consumptionViewController:didTapLikeOnAmbientNote:isLiked:), @"ambient note like confirm"))
        %init(NoteHearts, IGTNotesTrayRow = row, IGTNotesGrid = grid, IGTNotesTray = tray);

    Class storyReactions = objc_getClass("_TtC21IGStoryQuickReactions31IGStoryQuickReactionsController");
    if (IGTCanHook(storyReactions, @selector(quickReactionsView:sourceEmojiButton:didTapEmoji:), @"story emoji confirm"))
        %init(StoryEmoji, IGTStoryQuickReactions = storyReactions);
    Class dmMessage = objc_getClass("IGDirectMessageSectionController");
    if (IGTCanHook(dmMessage, @selector(messageCellDidDoubleTap:), @"message double-tap confirm"))
        %init(MessageDoubleTap, IGTDirectMessageSection = dmMessage);

    Class follow = objc_getClass("_TtC11IGFollowing18IGFollowController");
    if (IGTCanHook(follow, @selector(didPressFollowButtonWith:), @"follow confirm")
        && IGTCanHook(follow, @selector(didPressFollowButtonFromControlEvent), @"follow control confirm"))
        %init(Follows, IGTFollowController = follow);
    Class bloksFollow = objc_getClass("IGBloksFollowButtonComponentController");
    if (IGTCanHook(bloksFollow, @selector(_tapped), @"bloks follow confirm") && IGTCanHook(bloksFollow, @selector(_tappedWithUser:), @"bloks follow user confirm"))
        %init(BloksFollows, IGTBloksFollowButton = bloksFollow);
    Class reelFollow = objc_getClass("_TtC37IGSundialViewerFollowButtonTapHandler37IGSundialViewerFollowButtonTapHandler");
    Class meta = reelFollow ? object_getClass(reelFollow) : nil; // class methods
    if (IGTCanHook(meta, @selector(handleFollowButtonTapWithMediaAccess:userSession:interactionCoordinator:followController:loggingProvider:cell:isToastEnabled:designatedController:), @"reel follow confirm")
        && IGTCanHook(meta, @selector(handleFollowButtonTapWithMediaAccess:userSession:interactionCoordinator:followController:loggingProvider:cell:isToastEnabled:designatedController:sourceProfileUserID:), @"reel follow source confirm"))
        %init(ReelFollows, IGTReelFollowTap = reelFollow);

    Class refresh = objc_getClass("_TtC5BCNDS17BCNRefreshControl");
    if (IGTCanHook(refresh, @selector(scrollViewDidEndDragging:), @"refresh confirm")) %init(Refresh, IGTRefreshControl = refresh);

    Class home = objc_getClass("_TtC14IGHomeMainFeed28IGHomeMainFeedViewController");
    if (IGTCanHook(home, @selector(scrollToTopOnTappedTabBar), @"home tab confirm")) %init(HomeTab, IGTHomeTab = home);
    // The inner feed controller (Swift or ObjC, whichever this build uses) may be told directly too.
    Class feedSwift = objc_getClass("_TtC15IGMainFeedSwift30IGMainFeedViewController_swift");
    if (IGTCanHook(feedSwift, @selector(scrollToTopOnTappedTabBar), @"feed tab confirm")) %init(FeedTab, IGTFeedTab = feedSwift);
    Class feedObjC = objc_getClass("IGMainFeedViewController_objc");
    if (IGTCanHook(feedObjC, @selector(scrollToTopOnTappedTabBar), @"objc feed tab confirm")) %init(FeedTabObjC, IGTFeedTabObjC = feedObjC);
    Class reelsFeed = objc_getClass("IGSundialFeedViewController");
    if (IGTCanHook(reelsFeed, @selector(triggerRefreshFromTabTap), @"reels tab confirm")) %init(ReelsTab, IGTReelsTab = reelsFeed);

    if (IGTCanHook(UIScrollView.class, @selector(_scrollToTopIfPossible:), @"jump to top confirm")) %init(ScrollToTop);
}
