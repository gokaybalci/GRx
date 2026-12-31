// Shared helpers for all hook files. Every file is ObjC++ (.xm/.mm) so linkage matches.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Logs to the device console and to GRx.log, in the shared app group when signing grants one, so the
// notification extension's lines show up too (Settings › Debug › Share log).
void IGTLogLine(NSString *line);
NSURL *IGTLogFileURL(void);
#define IGTLog(fmt, ...) IGTLogLine([NSString stringWithFormat:fmt, ##__VA_ARGS__])

// Signing and storage (Helpers.mm, Keychain.mm). GRx also loads into Instagram's notification extension,
// where only the storage fixes and Notifications.xm run.
id IGTEntitlement(NSString *key);
BOOL IGTIsExtension(void);
NSString *IGTSharedAppGroup(void); // first signed app group, shared by the app and its extensions; nil if none
BOOL IGTKeychainFixOn(void);       // "Keep me logged in"; true until set, also in the extension

// Settings (Settings.mm). Stored on the device in NSUserDefaults; defaults live in the schema there.
BOOL IGTFlag(NSString *key);
NSString *IGTString(NSString *key);
double IGTNumber(NSString *key);
void IGTSet(NSString *key, id value);
void IGTOpenSettings(void);
// Settings pages (Pages/*.mm, one file per page). A page is an array of sections:
//   @{ @"title", @"footer", @"items": @[item, ...] }
// An item is a dictionary; what it has decides the row:
//   key + default (BOOL)      → switch                 key + default + choices → pick one, shows the label
//   key + default + color     → color well             page: IGTPageBlock     → opens a sub-page
//   key + default + slider: @[min, max] → slider (stores a number)
//   action: IGTActionBlock    → runs on tap            info: text             → "How It Works" row
// Optional on any row: title, subtitle, icon (SF Symbol name), badge (@"New"), detail (IGTDetailBlock, gray
// text before the chevron). Defaults are registered from every page, sub-pages included.
typedef NSArray<NSArray<NSString *> *> *(^IGTChoices)(void); // rows of @[value, label]
typedef NSArray<NSDictionary *> *(^IGTPageBlock)(void);
typedef void (^IGTActionBlock)(UINavigationController *nav);
typedef NSString *(^IGTDetailBlock)(void);
NSString *IGTOnOff(NSString *key); // @"On" / @"Off" for a flag, for detail blocks
UIViewController *IGTPageViewController(NSString *title, IGTPageBlock page); // push your own sub-pages with this
void IGTExportSettings(UIViewController *from); // every setting as a .plist, saved to Files
NSDictionary *IGTSettingsSnapshot(void);        // every page setting's stored value, key without "grx."
// Pages/About.mm: applies a backup (only known keys with the right type); count applied, or -1 if not a dictionary.
int IGTApplySettings(id plist);
extern BOOL gIGTBulkApply; // set while a restore or reset writes many settings: not user edits (Themes ignore them)

// One function per page; an empty array hides the page's row in the main menu.
NSArray<NSDictionary *> *IGTPrivacyPage(void);
NSArray<NSDictionary *> *IGTDownloadsPage(void);
NSArray<NSDictionary *> *IGTAdsPage(void);
NSArray<NSDictionary *> *IGTFiltersPage(void);
NSArray<NSDictionary *> *IGTConfirmationsPage(void);
NSArray<NSDictionary *> *IGTFeedPage(void);
NSArray<NSDictionary *> *IGTReelsPage(void);
NSArray<NSDictionary *> *IGTStoriesPage(void);
NSArray<NSDictionary *> *IGTMessagesPage(void);
NSArray<NSDictionary *> *IGTProfilesPage(void);
NSArray<NSDictionary *> *IGTProfileAnalyzerPage(void);
NSArray<NSDictionary *> *IGTStoriesArchivePage(void);
NSArray<NSDictionary *> *IGTInterfacePage(void);
NSArray<NSDictionary *> *IGTThemesPage(void);
NSArray<NSDictionary *> *IGTGeneralPage(void);
NSArray<NSDictionary *> *IGTAboutPage(void); // the "GRx" page: icon, backups, troubleshooting
NSArray<NSDictionary *> *IGTAccountPage(void); // GRx account: log in, save/restore settings on the server
NSString *IGTAccountName(void);                // logged-in GRx username, or nil
void IGTAccountSaveFollows(void);              // backs up the follower scans to the GRx account, if logged in

// Selected chat theme as @{background, accent} UIColors (+ pattern: UIImage once downloaded), or nil for Instagram's own.
NSDictionary *IGTChatThemeColors(void);
typedef NS_ENUM(NSInteger, IGTPaletteKind) { IGTPaletteBackground, IGTPaletteCard, IGTPaletteDim, IGTPaletteText, IGTPaletteTile,
    IGTPaletteLine, IGTPaletteOn, IGTPaletteThumb, IGTPaletteOffTrack };
UIColor *IGTPalette(IGTPaletteKind kind); // GRx's settings colors: the theme's, or the dark default
BOOL IGTSettingsIsLight(void);
UIColor *IGTMixColors(UIColor *a, UIColor *b, CGFloat t);
void IGTAskRestart(NSString *message); // confirm, then close Instagram so it reopens with the new look
extern NSString *const IGTSettingsChangedNotification;

// Hook safety: class exists and implements `sel` itself (not inherited).
// For class methods pass the metaclass: object_getClass(cls).
BOOL IGTCanHook(Class cls, SEL sel, NSString *what);
extern int gIGTHooksOn, gIGTHooksSkipped; // counted by IGTCanHook, shown in the launch banner

// UI (Helpers.mm)
UIWindow *IGTKeyWindow(void);
UIViewController *IGTTopViewController(void);
void IGTConfirm(NSString *title, NSString *action, void (^go)(void));
void IGTToast(NSString *text);
UIColor *IGTColorFromHex(NSString *hex);
NSString *IGTHexFromColor(UIColor *color);

void IGTShowImage(UIImage *image);
UIImage *IGTPillImage(void);
UIButton *IGTPillButton(NSString *label, void (^tap)(void));
UIImage *IGTAppIconImage(NSString *name);
NSString *IGTLongestText(UIView *root);

// Object ivar by name, or nil if missing or not an object.
id IGTIvar(id obj, const char *name);
id IGTSafeValue(id obj, NSString *key); // KVC that returns nil instead of throwing
void IGTPlacePillAboveUFI(UIView *ufi, UIButton *pill, CGFloat gap);
id IGTObjGetter(id obj, SEL sel);       // calls a getter only if it returns an object
// System full-screen player, its speed menu goes up to 4×. `closed` (may be nil) runs once it's gone.
void IGTPlayVideo(NSURL *url, void (^closed)(void));
BOOL IGTIsSystemPlayer(id player);      // the AVPlayer IGTPlayVideo made: Video Speed leaves it to that menu
UIColor *IGTRGB(uint32_t hex);          // 0xRRGGBB

// Retains a block as a gesture/control target.
@interface IGTBlockTarget : NSObject
@property (nonatomic, copy) void (^block)(id sender);
- (void)fire:(id)sender;
@end

// Stories (Privacy.xm): mark the story most recently kept unseen as seen.
void IGTMarkCurrentStorySeen(BOOL quiet);
// Stories (Stories.xm): the story viewer on screen, found from the story overlay (458 skips the viewer's own callbacks).
id IGTActiveStoryViewer(void); // the story's section controller (or viewer); answers currentStoryItem
// Stories Archive (Archive.xm): saves your own stories in the reel the viewer shows.
void IGTArchiveReel(id viewer);

// Downloads (Downloader.mm): saves every photo/video of an IGMedia (all carousel items), as the Downloads page says.
void IGTDownloadMedia(id media);
NSURL *IGTPlayableVideoURL(id video); // best progressive MP4, else Instagram's pick for this network

// Google Fonts (Fonts.mm): register downloaded families (call before reading appFont), and the browser screen.
void IGTRegisterDownloadedFonts(void);
void IGTDownloadMissingAppFont(void);
UIViewController *IGTGoogleFontsViewController(void);

// Redirect C function calls by symbol name in every image but GRx's (Rebind.mm).
typedef struct { const char *name; void *replacement; } IGTRebinding;
void IGTRebindSymbols(const IGTRebinding *rebindings, int count);

// Unfollower tracker (Follows.xm)
void IGTResetFollowData(void);
void IGTRunFollowScan(BOOL manual); // once a day on its own; manual = "Check now"
// The signed-in Instagram account is `pk` (kept in grx.myPK); a change swaps in that account's spoofing and follower data.
void IGTNoteAccount(NSString *pk);
BOOL IGTIsPerAccountKey(NSString *key); // a setting kept per Instagram account (key without "grx."): never synced

// Instagram model selectors we call (verified in 457.0.0; always respondsToSelector-guarded).
@protocol IGTMediaLike <NSObject>
@optional
- (id)items;
- (id)photo;
- (id)video;
- (id)sponsoredPostInfo;
- (id)imageURLForWidth:(double)width;
- (id)videoURLForCurrentNetworkConditions;
- (id)videoVersions;
- (id)buttons;
- (id)commentButton;
- (id)currentStoryItem;
- (id)media;
- (BOOL)isSponsored;
- (void)advancePastLastItemWithNavigationAction:(NSInteger)action;
@end

// Reels (Feed.xm): the IGMedia of the reel whose cell contains `view` (any view inside the reel cell).
id IGTReelMedia(UIView *view);
// Ads (Pages/Ads.mm): YES when Hide All Ads is on or this place's own ad switch is.
BOOL IGTHideAds(NSString *key);
// Privacy lists (Privacy.xm): chosen entries as id → name (nil name removes), and recently seen [id, name] pairs, newest first.
NSDictionary<NSString *, NSString *> *IGTPrivacyList(NSString *key);
void IGTPrivacyListSet(NSString *key, NSString *id_, NSString *name);
NSArray<NSArray<NSString *> *> *IGTPrivacyRecent(NSString *key);
// Filters (Filters.xm): a newline-separated list setting (hidden words, hidden accounts), trimmed, empties dropped.
NSArray<NSString *> *IGTFilterList(NSString *key);
// Messages (Chats.xm): the unsent messages log page.
void IGTOpenUnsentLog(UINavigationController *nav);
// Downloads page (Downloader.mm, Follows.xm): the audio page's track via the share sheet; the logged-in IGUserSession.
void IGTDownloadAudio(NSURL *url, NSString *title);
id IGTFindUserSession(void);
NSURLRequest *IGTWebAPIRequest(NSString *path);
NSURLSession *IGTWebAPISession(void);
// Profiles (Follows.xm): whether `pk` was in your followers at GRx's last follower check; nil if never checked.
NSNumber *IGTTrackedFollower(NSString *pk);
// Profile Analyzer (Follows.xm data, Pages/ProfileAnalyzer.mm screen)
NSDictionary *IGTFollowList(NSString *name); // @"Followers"/@"Following": snapshot {pk: username}, pics {pk: url}, date, changes
NSInteger IGTFollowScanCount(void);
BOOL IGTFollowScanRunning(void);
NSString *IGTFollowScanProgress(void);       // "Followers (1 of 2): 340 of 1,204", or nil when idle
NSDictionary *IGTFollowData(void);           // every account's follower lists on this phone, for the account backup
void IGTReplaceFollowData(NSDictionary *data);
id IGTCurrentUser(void); // your IGUser, or nil
extern NSString *const IGTFollowScanChangedNotification; // a scan started or ended
NSDictionary *IGTProfileAnalyzerRow(NSDictionary *menuRow); // main-menu row that opens the dashboard
UIViewController *IGTProfileAnalyzerViewController(void);
NSString *IGTProfilePicURL(id user); // Follows.xm: profile picture URL string, or nil
// Instagram's IGUserSession, from any view controller holding one (Follows.xm); nil before the UI is up.
// Stories Archive (Archive.xm): the saved-stories screen.
void IGTOpenStoriesArchive(UINavigationController *nav);
// A row that is a whole custom view, drawn without a card: item @"view": IGTViewBlock (Settings.mm).
typedef UIView *(^IGTViewBlock)(UINavigationController *nav);
// Themes (Pages/Themes.mm): name of the theme in use, for the main menu.
NSString *IGTCurrentThemeName(void);
// Files (Fonts.mm): the system file picker; `types` are UTTypes, `picked` gets local copies.
void IGTPickFiles(UIViewController *from, NSArray *types, BOOL multiple, void (^picked)(NSArray<NSURL *> *urls));
// Imports .ttf/.otf files into GRx's font library and makes the last one the app font.
void IGTImportFonts(UIViewController *from, void (^done)(void));
extern BOOL gIGTKeyboardHooked; // Appearance.xm: the "keyboard" setting works on this iOS
// GRx page (Pages/About.mm, Links.xm): runs `go` after Face ID / passcode when Lock Settings is on.
void IGTUnlockSettings(void (^go)(void));
NSArray<NSDictionary *> *IGTShortcutsPage(void); // instagram://grx links
