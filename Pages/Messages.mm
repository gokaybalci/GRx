// Messages page: unsent messages, notes, Quick Controls. Hooks in Chats.xm.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTMessagesPage(void) {
    return @[
        @{ @"title": @"Unsent Messages", @"footer": @"Messages are kept on this phone only. Reloading the chat from Instagram removes them.", @"items": @[
            @{ @"key": @"keepUnsent", @"title": @"Keep Unsent Messages", @"default": @YES },
            @{ @"key": @"keepMineToo", @"title": @"Keep Mine Too", @"default": @YES,
               @"subtitle": @"Also keep messages you unsend yourself. When off, unsending your own message removes it from the chat as usual." },
            @{ @"key": @"askBeforeInboxRefresh", @"title": @"Ask Before Refreshing Inbox", @"default": @YES,
               @"subtitle": @"Pulling down to refresh the chats list removes kept messages." },
            @{ @"key": @"alertUnsent", @"title": @"Alert When a Message Is Unsent", @"default": @NO },
            @{ @"key": @"unsentLog", @"title": @"Keep a Log", @"default": @NO },
            @{ @"title": @"Unsent Messages Log", @"action": [^(UINavigationController *nav) { IGTOpenUnsentLog(nav); } copy] },
        ] },
        @{ @"title": @"Notes", @"items": @[
            @{ @"key": @"holdToCopyNote", @"title": @"Hold to Copy Note Text", @"default": @NO },
        ] },
        @{ @"title": @"Quick Controls",
           @"footer": @"A per-chat panel to turn features on or off and open saved data for that chat.", @"items": @[
            @{ @"key": @"quickControlsPlusMenu", @"title": @"In the + Menu", @"default": @YES,
               @"subtitle": @"Add Quick Controls to the + menu inside chats." },
            @{ @"key": @"quickControlsButton", @"title": @"Floating Button", @"default": @NO,
               @"subtitle": @"Show a draggable Quick Controls button inside chats. Its position is saved." },
        ] },
        @{ @"title": @"More", @"items": @[
            // Same key as the Ads page's row (one switch, shown in both places).
            @{ @"key": @"hideChatCallButtons", @"title": @"Hide Call Buttons", @"default": @YES,
               @"subtitle": @"Removes the audio and video call buttons at the top of chats, so you can't start a call by accident." },
            @{ @"key": @"swipeUpDisappearing", @"title": @"Swipe Up for Disappearing Messages", @"default": @"off",
               @"choices": [^{ return @[ @[@"on", @"On"], @[@"off", @"Off"] ]; } copy] },
        ] },
        @{ @"title": @"See Also", @"items": @[
            @{ @"title": @"Seen Receipts & Typing", @"page": [^{ return IGTPrivacyPage(); } copy] },
        ] },
    ];
}
