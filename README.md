# GRx

![GRx settings on iPhone (mockup)](docs/screenshot.png)

A personal Instagram tweak for sideloading (Feather). No jailbreak, no Substrate, no server: every
feature has a switch in an in-app settings screen, stored on the device.
Built against Instagram **458.0.0** (`com.burbn.instagram`).

> **Account risk.** Instagram's terms forbid modified clients. A modified client can bring login
> challenges, action blocks or account suspension. **Test with a throwaway account first.**

## Open the settings

- **Tap the pill** in the header of your own profile (left of Instagram's icons), or
- **tap the banner** that appears for a few seconds at launch (it also shows how many hooks matched), or
- **Long-press the Home tab**, or
- **3-finger long-press anywhere** (fallback that works even if every Instagram hook is skipped).

Defaults are the owner's preferences. FEATURES.md tracks what's built (✅), planned (➕) and
deliberately not built (⛔).

## Files

| File | Purpose |
|---|---|
| `Settings.mm` | Settings schema (defaults + UI in one table), storage, settings screen, entry gestures, light/dark override |
| `Clutter.xm` | Ads & Clutter: cards between stories, Reels buttons and promos, Explore banner, Meta AI, chat intro sheets |
| `Filters.xm` | Hide feed posts by AI label, date, type, words, accounts and counts; hide seen or muted people from the stories bar |
| `Confirmations.xm` | Ask before comment likes, notes, story emoji, follows, refreshes, tab taps and jump to top |
| `Chats.xm` | Keep unsent messages (log and alerts), Quick Controls, hold a note to copy, swipe-up disappearing messages |
| `Audio.xm` | Download button on the audio page |
| `Archive.xm` | Stories Archive: saves your own stories and their viewers |
| `Notifications.xm` | Silences notifications about new Instants while Instants are hidden (runs in the notification extension) |
| `Links.xm` | `instagram://grx` links for the Shortcuts app (page links, and switch links behind Settings Lock and a confirm) |
| `Migrate.mm` | One-time move of settings and files from the old IGG name to GRx |
| `Logic.h`, `tests/` | Pure rules with a host-side test (`make test`) |
| `Tweak.xm` | Debug screen logging and confirmations (likes, reposts, reels, stories, calls) |
| `Privacy.xm` | Story seen (with mark-seen on demand), typing indicator |
| `Stories.xm` | Story download and mark-seen buttons, skipping sponsored stories |
| `Feed.xm` | Feed filters, Explore and reels ads, Meta AI on posts, autoplay, downloads (feed and reels) |
| `Reels.xm` | Reels auto-advance, video speed, daily reels limit |
| `Social.xm` | Copy comments, profile photo zoom, Threads notifications in Activity, Threads button on profiles |
| `Messages.xm` | Hide call and Blend buttons, open web links in Safari |
| `Tabs.xm` | Tab hiding, Home-tab long-press |
| `Appearance.xm` | App font, pure black |
| `Fonts.mm` | Fonts page: Google Fonts; downloads into Library/GRx-Fonts, registered with CoreText at launch |
| `ChatThemes.xm` | Chat theme recoloring |
| `Downloader.mm` | Saves an `IGMedia` (every carousel item) to Photos |
| `Follows.xm` | Unfollower tracker (passive scans of your own Followers/Following lists) and its report |
| `Keychain.mm`, `Rebind.mm` | Keychain fix for sideloading: drops Meta's access group; installed by dyld interposing and by rewriting Instagram's symbol slots |
| `Session.xm` | App-group fix: private folder for the stripped app-group container, and `group.…` NSUserDefaults suites redirected to app-local suites (Instagram keeps the signed-in account there) |
| `Helpers.mm`, `IGT.h` | Shared helpers and declarations |
| `tools/objc_dump.py` | Lists ObjC classes, methods, category methods and ivars in an Instagram build (handles chained fixups, which `llvm-objdump` does not) |

Adding a feature: add a row to the schema in `Settings.mm`, a `%group` with the hook, and an
`IGTCanHook(...)` + `%init(...)` line in that file's `%ctor`.

## Target facts (458.0.0)

- Bundle ID `com.burbn.instagram`, `MinimumOSVersion` 16.3, arm64, `cryptid 0` (decrypted)
- Most model and UI code (`IGMedia`, `IGPhoto`, `IGVideo`, `IGTabBar`…) lives in
  `Frameworks/FBSharedFramework.framework`, not the main binary.
- Instagram ships its own alternate app icons (`CFBundleAlternateIcons`). `build_ipa.py` deletes them and
  installs GRx's sixteen from `icons/` (drawn by `tools/make_icons.py`); the icon switcher lists whatever is there.
- Networking runs on Meta's Tigon stack and MQTT. GRx never touches it.

## Hook map

| Feature | Class | Method |
|---|---|---|
| Debug logging | `_TtC14IGHomeMainFeed28IGHomeMainFeedViewController`, `IGStoryViewerViewController`, `IGDirectThreadViewController` | `viewDidAppear:` |
| | `IGTabBarController` | `tabBar:didInternallySelectItemAtIndex:` |
| Feed like / repost confirm | `IGFeedItemUFICell` | `UFIButtonBarDidTapOnLike:`, `UFIButtonBarDidTapOnRepost:` |
| Reel like confirm, reel download | `_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI` | `didTapLikeButton`, `configureWithMedia:interactionCountVisibilityHelper:`, `commentButton` |
| Story like confirm | `_TtC22IGStoryLikesController38IGStoryLikesInteractionControllingImpl` | `handleStoryLikeTapWith:` |
| Call confirm | `IGDirectThreadCallButtonsCoordinator` | `_didTapButtonWithCallType:tapSource:` |
| Story seen | `_TtC27IGStoryItemSeenStateHandler27IGStoryItemSeenStateHandler` | `markItemAsSeen` |
| Typing | `IGDirectTypingStatusService` | `updateOutgoingStatusIsActive:threadKey:threadMetadata:typingStatusType:` |
| Feed filters (sponsored, suggested accounts, Threads) | `IGMainFeedListAdapterDataSource` | `objectsForListAdapter:` |
| Reels ads | `IGSundialFeedAdHandler` | `_isAdsFree` (Instagram's own ad-free path) |
| Story buttons, story ads | `IGStoryViewerViewController` | `viewDidAppear:`, `currentStoryItem`, `updateFocusedModelItem:`, `advancePastLastItemWithNavigationAction:` |
| Meta AI on posts | `IGFeedItemTextMediaAccessor` | `isEligibleForMetaAIContextualEntrypoint` |
| Threads notifications | `IGActivityFeedViewController` | `objectsForListAdapter:`; rows (`IGNewsStory`) matched on class name and `notificationName`/`destination` ("barcelona"/"threads") |
| Threads button (profile top bar) | `IGProfileNavigationItemsController` (Swift) | `generateBarButtonItems:placement:`; drops the item whose view is `barcelonaButton` |
| Reels auto-advance | `_TtC30IGSundialCommonUIVideoPlayback26IGSundialVideoPlaybackView` | `videoPlayerDidLoop:` |
| Video speed | `AVPlayer` | `setRate:`, `play` |
| Daily reels limit | `_TtC26IGSundialViewerVerticalUFI26IGSundialViewerVerticalUFI` | `configureWithMedia:interactionCountVisibilityHelper:` (counts distinct reels per day) |
| Explore ads | `_TtC28IGExploreViewControllerSwift26IGExploreListKitDataSource` | `objectsForListAdapter:` (`isSponsored` / `sponsoredPostInfo`, or on `-model`) |
| Copy comments | `_TtC14IGCommentCells13IGCommentCell` (base of all comment cells) | `layoutSubviews` |
| Settings pill on your profile | `_TtC24IGProfileNavigationSwift29IGProfileNavigationHeaderView` | `layoutSubviews` |
| Profile photo zoom | `IGProfileAvatarView` (ivar `_profilePic`) | `layoutSubviews` |
| Chat call buttons | `IGDirectThreadCallButtonsComponent` | `createCallingButtons` |
| Blend button | `IGDirectThreadBlendButtonController` | `blendBarButtonItem` |
| Open links in Safari | `IGBrowserController` | `presentBrowserWithBrowserSession:viewController:presentingPanGesture:forceFreshLoad:` (session `urlRequest`) |
| Autoplay | `IGFeedMediaPlaybackEligibility` | `isMediaEligibleForPlayback:mediaMap:withSubItem:` |
| Feed download | `IGFeedItemMediaCell` (ivar `_post`: `IGMedia`) | `layoutSubviews` |
| Tabs, settings gesture | `IGTabBar` | `layoutSubviews`, `buttons`; ids `mainfeed-tab`, `explore-tab`, `reels-tab`, `camera-tab`, `direct-inbox-tab` |
| App font | `UIFont` (class methods) | system-font methods, `fontWithName:size:`, `fontWithDescriptor:size:`, `preferredFontForTextStyle:`; converts the system font and Instagram Sans / Optimistic / Facebook Sans |
| Pure black | `UIView` | `setBackgroundColor:` (only dynamic colors that are dark gray in dark mode) |
| Chat theme paint | `IGDirectThreadViewController` | `viewDidLayoutSubviews` (background under the message list, accent tint) |
| Chat themes | `IGDirectThreadThemeProvider` | `themeForThreadAppearance:…`, `themeForThreadMessageAppearance:metadata:`; rebuilt via `IGDirectThreadTheme +_themeByResolvingInterfaceStyle:…` |
| Follows-you label | `IGProfileViewController -user` → `followsCurrentUser` (KVC), shown in the profile header |
| Unfollower tracker | `IGFollowListViewController` | `objectsForListAdapter:`; ivars `_contextPK`, `_followListType`, `_reachedUserListEnd`, `_followerUserCount`, `_followingUserCount` |
| Keychain fix | `SecItemAdd/CopyMatching/Update/Delete` | `__DATA,__interpose` |
| Media model | `IGMedia` → `IGPhoto`, `IGVideo` | `items`, `photo`, `video`, `sponsoredPostInfo`; `imageURLForWidth:`; `videoURLForCurrentNetworkConditions` |

Regenerate method lists for a new Instagram version:
```bash
python3 -I tools/objc_dump.py Payload/Instagram.app/Frameworks/FBSharedFramework.framework/FBSharedFramework '^IGMedia$'
```

## Build

Theos at `~/theos` (the installer fetches the Linux toolchain and SDKs; no Xcode needed):
```bash
make package FINALPACKAGE=1
```
Output: `.theos/obj/GRx.dylib` and a `.deb` in `packages/`. Check it doesn't link CydiaSubstrate
(only its own install path should mention MobileSubstrate):
```bash
llvm-otool -L .theos/obj/GRx.dylib
```

## Install and update with Feather

Each GRx version is published under [Releases](https://github.com/gokaybalci/GRx/releases)
(`GRx.dylib` and the `.deb`). The Instagram IPA is never published here.

1. Keep your own decrypted Instagram IPA in Feather's library.
2. Download the latest `GRx.dylib` from Releases on the phone.
3. In Feather, sign the Instagram IPA and add `GRx.dylib` under Tweaks, then install over the old one
   (same bundle ID keeps your login and settings).

Publish a new version (after bumping `Version:` in `control`):
```bash
make clean package FINALPACKAGE=1
```
```bash
gh release create v$(grep -oP '^Version: \K.*' control) .theos/obj/GRx.dylib packages/*_$(grep -oP '^Version: \K.*' control)_*.deb --title "GRx $(grep -oP '^Version: \K.*' control)"
```

## Check a new Instagram version

```bash
python3 -I tools/check_hooks.py Instagram-new.ipa
```
Lists every GRx hook as `ok`, `MISSING` (renamed or removed in that version: find the new name with
`tools/objc_dump.py`) or `system`. Run it before building an IPA for a new Instagram release.

## Build a Feather-ready IPA

```bash
python3 -I tools/build_ipa.py Instagram-decrypted.ipa .theos/obj/GRx.dylib dist/Instagram_GRx.ipa
```
It copies `GRx.dylib` into `Frameworks/` and adds `LC_LOAD_DYLIB @rpath/GRx.dylib` to the main
binary. If the input IPA already carries another tweak, add `--strip <name>` to remove that tweak's
load commands, files, extensions, icons and URL schemes first. The output is unsigned; Feather signs it.

## Updates through a Feather source

```bash
python3 -I tools/make_source.py dist/Instagram_GRx.ipa https://YOUR-HOST/SECRET-PATH/Instagram_GRx.ipa dist/source.json
```
Upload the IPA and `source.json` to the same private place, then in Feather: Sources › Add, paste the
`source.json` URL. Each new build (new Instagram or GRx version) changes the source's version string,
and Feather offers the update. Host both somewhere only you can reach (your own server under an
unguessable path, or a private storage link): anyone with the link can download the IPA, so don't
put them in a public GitHub repo.

## Inject and sign

Use a **clean decrypted IPA**. Don't inject into an IPA that already has another tweak injected: its
load commands stay behind and the tweaks conflict.

- **Feather:** add `GRx.dylib` (or the `.deb`) under Tweaks in the signing options.
- **cyan:**
  ```bash
  cyan -i Instagram-457-clean.ipa -o Instagram-457-grx.ipa -f .theos/obj/GRx.dylib
  ```

Feather checklist:
- [ ] `.p12` + password, and a `.mobileprovision` for the same certificate (paid developer account;
      free 7-day certificates are impractical)
- [ ] The device's UDID is in the profile
- [ ] Bundle ID matches the profile's App ID (a wildcard profile is easiest); keep it different from
      the App Store Instagram if both are installed
- [ ] Keep `InstagramNotificationExtension.appex` and sign it with the same app group as the app: GRx
      moves Instagram's shared data into that group so notifications show the message, not "Missed updates"
- [ ] Logs: in GRx settings, GRx › Troubleshooting › **Share Log** sends `GRx.log` from the phone (AirDrop, Notes…).
  With a USB cable instead:
  ```bash
  idevicesyslog | grep '\[GRx\]'
  ```
  `loaded` means GRx is in. `skipping … hook` names a hook that doesn't match this Instagram version.

## Staying alive across Instagram updates

- Every hook is its own `%group`, installed only if the class exists **and implements the method
  itself** (`IGTCanHook`). A renamed class logs `skipping … hook` instead of crashing, and the check
  prevents accidentally hooking a UIKit method app-wide.
- Chat themes copy the original theme field by field. If a getter is missing, GRx keeps Instagram's
  theme and logs the theme class's method list, so the key list can be fixed.
- On each Instagram release, rerun `tools/objc_dump.py` on the hook-map classes and compare.
