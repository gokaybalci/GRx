// Your own seen/typing signals. DM read receipts: use Instagram's built-in
// Settings > Messages > Read receipts, which is more reliable than a hook.
#import "IGT.h"

@interface IGStoryItemSeenStateHandler : NSObject
- (void)markItemAsSeen;
@end
@interface IGDirectTypingStatusService : NSObject @end

// The story most recently kept unseen; the eye button or a like marks it seen on purpose.
static __weak id gPendingSeenHandler;
static BOOL gBypassSeenBlock;

void IGTMarkCurrentStorySeen(BOOL quiet) {
    id handler = gPendingSeenHandler;
    if (!handler) { if (!quiet) IGTToast(@"Nothing to mark seen"); return; }
    gBypassSeenBlock = YES;
    [handler markItemAsSeen];
    gBypassSeenBlock = NO;
    gPendingSeenHandler = nil;
    if (!quiet) IGTToast(@"Marked seen");
}

%group StorySeen
%hook IGStoryItemSeenStateHandler
- (void)markItemAsSeen {
    if (IGTFlag(@"noStorySeen") && !gBypassSeenBlock) {
        gPendingSeenHandler = self;
        return;
    }
    %orig;
}
%end
%end

%group Typing
%hook IGDirectTypingStatusService
- (void)updateOutgoingStatusIsActive:(BOOL)active threadKey:(id)key threadMetadata:(id)metadata typingStatusType:(NSInteger)type {
    if (active && IGTFlag(@"hideTyping")) return; // "stopped typing" still goes through
    %orig;
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class seen = objc_getClass("_TtC27IGStoryItemSeenStateHandler27IGStoryItemSeenStateHandler");
    if (IGTCanHook(seen, @selector(markItemAsSeen), @"story seen"))
        %init(StorySeen, IGStoryItemSeenStateHandler = seen);
    if (IGTCanHook(objc_getClass("IGDirectTypingStatusService"),
                   @selector(updateOutgoingStatusIsActive:threadKey:threadMetadata:typingStatusType:), @"typing"))
        %init(Typing);
}
