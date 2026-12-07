// Your own seen/typing signals. DM read receipts: use Instagram's built-in
// Settings > Messages > Read receipts, which is more reliable than a hook.
#import "IGT.h"

@interface IGStoryItemSeenStateHandler : NSObject @end
@interface IGDirectTypingStatusService : NSObject @end

%group StorySeen
%hook IGStoryItemSeenStateHandler
- (void)markItemAsSeen {
    if (IGTFlag(@"noStorySeen")) return;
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
    Class seen = objc_getClass("_TtC27IGStoryItemSeenStateHandler27IGStoryItemSeenStateHandler");
    if (IGTCanHook(seen, @selector(markItemAsSeen), @"story seen"))
        %init(StorySeen, IGStoryItemSeenStateHandler = seen);
    if (IGTCanHook(objc_getClass("IGDirectTypingStatusService"),
                   @selector(updateOutgoingStatusIsActive:threadKey:threadMetadata:typingStatusType:), @"typing"))
        %init(Typing);
}
