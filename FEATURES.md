# GRx feature roadmap

Features grouped by area.
✅ = in GRx now · ➕ = can build (each with its own settings switch) · ⛔ = won't build (reason given)

## Feed
- ✅ Like confirmation (`confirmLikes`)
- ✅ Repost confirmation (`confirmReposts`)
- ✅ Download button on posts: photos, video, every carousel item (`downloadButton`)
- ➕ Full action menu: repost, expand, copy caption, show post date
- ✅ Hold a video to open it in the system player (feed video paused meanwhile), its speed menu adds 4× (`holdToExpand`, on by default)
- ✅ Long-press a comment to copy it (`copyComments`)
- ➕ GIF comment actions (open, copy link or title, save); image comment actions (save, share)
- ➕ Post any Giphy GIF as a comment; stop the "Create Avatar" pop-up on GIF tap
- ➕ Hide comments preview; hide the full-screen button on feed reels
- ✅ Don't autoplay videos (`disableFeedAutoplay`)
- ➕ Start expanded videos muted
- ➕ Open Following feed first; keep my place when I return; no refresh on home double-tap or on return from background
- ➕ Floating (collapsing) stories bar
- ➕ Grid feed mode (columns, cell shape, info bar, poster, stories bar, remember mode)
- ✅ Hide sponsored posts in the home feed (`hideSponsoredFeed`)
- ✅ Hide suggested accounts, Facebook suggestions and Threads posts (`hideSuggestedUsers`, `hideFacebookSuggestions`, `hideThreadsPosts`; match rules need confirming on device)
- ✅ Hide Meta AI on posts (`hideMetaAI`)
- ➕ Feed filtering: hide suggested posts, suggested reels, suggested users, Threads posts, stories bar, or all posts; hide by like-count range
- ➕ Content filters: date posted, AI-labeled, paid partnerships, content type, video length, hidden words, hidden accounts

## Stories
- ✅ Download button on stories (`storyButtons`)
- ➕ Repost, expand; movable buttons; button look (blur, solid, glass)
- ✅ Don't mark stories seen (`noStorySeen`)
- ✅ Eye button marks the current story seen (`storyButtons`); mark seen when I like or reply (`markSeenOnStoryLike`, `markSeenOnStoryReply`)
- ✅ Always mark seen for chosen accounts (`storyAlwaysSeen`); remember watched stories on this phone (`rememberWatchedStories`)
- ➕ Stop auto-advance; next story after like
- ➕ Detailed time format
- ➕ Mentions button
- ➕ Search your own story viewers; keep your viewer lists (stories archive, top viewers, starred viewers)
- ➕ Show quiz answer; show poll votes before voting; unblur "message to reveal" stories
- ✅ Confirm story like (`confirmStoryLikes`)
- ➕ Confirm emoji or avatar reaction, and reaction stickers
- ➕ Hold the stories bar to expand profile pictures and highlight covers
- ➕ Creation: videos as photo stickers, 30-second music, gradient text
- ➕ Playback controls: speed, volume, skip, frame step, PiP, save frame
- ✅ Skip sponsored stories (`hideStoryAds`)
- ➕ Stories filtering: suggested users, trending, music, Meta AI and Threads cards
- ✅ Hide the "Recent Stories" screen between stories (`hideStoryNetego`)
- ✅ Hide the "Share what's on repeat" music card between stories (`hideStoryMusic`)
- ➕ Hide story comments

## Reels
- ✅ Download: long-press the comment button (`downloadButton`)
- ✅ Hide the suggested accounts card between reels (`hideReelsSuggestedUsers`)
- ✅ Hide the "You reposted this reel" sheet after reposting (always)
- ➕ Full action menu: share, repost, copy caption, show date
- ✅ Like confirmation (`confirmReelLikes`)
- ➕ Repost confirmation
- ✅ Play the next reel when one ends (`reelsAutoAdvance`)
- ✅ Video speed for all videos (`videoSpeed`)
- ➕ Hold to pause; always show the progress bar; PiP when leaving
- ➕ Playback controls (speed kept across reels, volume, skip, frame step, floating button)
- ✅ Daily reels limit with "watch 10 more" (`reelsDailyLimit`)
- ➕ Scroll limits; time limit with break reminders and usage stats
- ➕ No refresh on Reels-tab tap
- ✅ Hide reels ads (`hideReelsAds`)
- ➕ Reels filtering: suggested users, by like count
- ➕ Landscape player for long videos
- ✅ Open password-locked reels (a button reads the code the overlay already carries; on by default, switch in Reels)

## Messages (DMs)
- ✅ Mark messages seen myself (`dmSeenMode`); always send seen in chosen chats (`dmAlwaysSeen`); send seen when I send or reply (`dmSeenOnSend`) or react (`dmSeenOnReact`)
- ➕ Send seen when I type or react; leave chat after seen
- ✅ Hide that I'm typing, all chats (`hideTyping`)
- ➕ Typing shown only in selected chats
- ✅ Confirm audio and video calls (`confirmCalls`)
- ➕ Confirm double-tap like, reactions, create group, pull to refresh
- ➕ Block incoming calls
- ➕ Hide or lock chats (Face ID), hide from share sheet, exclude from badge; pin chats (inbox and share sheet)
- ➕ Action button on chat media; download voice messages; send audio files as voice messages; send files; longer voice recordings
- ➕ GIF message actions
- ➕ Notes: copy text, download or expand note video and audio, like and reaction confirmations, custom note colors and themes
- ✅ Chat themes: 11 presets + custom background/accent colors (`chatTheme`)
- ✅ Chat backgrounds: 4 patterns (stars, waves, leaves, doodles) you download from the GRx server when you want them
- ✅ Themes: Starry Night, Ocean, Garden, Doodles and Terminal (green phosphor, monospaced), each with its own colors, chat background and font; each also recolors the whole app (Theme Colors Everywhere) and sets its own app icon, and picking one offers a restart
- ➕ Chat themes: bubble colors, gradients, background images, import/export
- ➕ Chat filters; accurate last-active date; block swipe-up into disappearing mode
- ➕ Instants: action button, upload from gallery, disable Instants, confirmations, mark seen manually
- ✅ Keep unsent messages, marked with a red-orange ✕ in the chat, with an alert naming who unsent and a log (`keepUnsent`, `keepMineToo`, `markUnsent`, `alertUnsent`, `unsentLog`)
- ⛔ Removed-reaction alerts (keeps what others chose to delete)
- ⛔ Allow view-once and Instants screenshots, open saved view-once media, save media in disappearing chats, auto-save view-once and Instants, hide screenshot alerts (defeats the sender's privacy choice)
- ⛔ Activity tracker: watch selected people's online, typing and seen status in the background with logs and alerts (tracks other people)
- ⛔ Call recording with auto-record (recording without consent; illegal in many places)

## Profiles
- ➕ "Follows you" status on profiles and in lists
- ✅ Hold a profile photo to see it full size and save it (`profilePhotoZoom`, off by default)
- ✅ Action button at the top of profiles: profile info, view/save the HD profile picture, copy username/name/bio/ID/link, share (`profileActionButton`, `profileActionTap`)
- ✅ Follow label style (`followLabelStyle`) and the label in followers & following lists (`followsYouLabelLists`)
- ✅ Profile spoofing: your own name, counts and badge, on this device only (`profileSpoof`), per Instagram account
- ➕ Action button: download posts, copy URL
- ➕ Follow confirmation
- ➕ Grid info overlay (date, likes, comments, views, reposts, shares)
- ➕ Record profiles *I* visit (local history)
- ➕ Follow-back check on your own account (who doesn't follow you back)
- ➕ Track your own sent follow requests (pending, accepted, rejected)
- ⛔ Profile spoofing: fake follower counts, media or verified badge (made for fake screenshots)
- ⛔ Watch or check tracked profiles and Media Watch auto-downloads of other accounts (monitoring and harvesting other users)
- ⛔ Background scans of other accounts' followers or following (harvesting user data)

## Interface, ads, clutter
- ✅ Hide ads in feed, stories, Explore and reels (`hideSponsoredFeed`, `hideStoryAds`, `hideExploreAds`, `hideReelsAds`)
- ✅ Hide Explore, Reels, Create and Inbox tabs (`hideTab*`)
- ➕ Hide Profile tab; customize the tab bar; choose the launch tab; Messages-only mode on a schedule
- ➕ Explore: hide reels, all content, search history, suggested accounts, Discover People
- ✅ Hide call buttons and the Blend button in chats (`hideChatCallButtons`, `hideBlendButton`)
- ✅ Hide Threads notifications in Activity (`hideThreadsNotifications`)
- ✅ Hide the Threads button in the profile top bar (`hideThreadsButton`)
- ➕ Chats: hide flag and label buttons, active bar, suggestions, AI chat button, QuickSnap
- ➕ Hide UFI buttons; hide the repost button
- ✅ Hide in-app message, activity and other-account banners (`hideMessageBanners`, `hideActivityBanners`, `hideOtherAccountBanners`)
- ✅ Remove tracking from copied Instagram links (`cleanCopiedLinks`)
- ✅ Light or dark override (`appearance`); pure black in dark mode (`trueBlack`)
- ✅ App icon switcher (Themes → Customize, and GRx tab): Instagram's camera in ten styles, the GRx pill and one for each built-in theme, replacing Instagram's alternates (`appIcon`; `icons/`, `tools/make_icons.py`)
- ✅ App font: any installed font family, app-wide (`appFont`)
- ✅ Get more fonts: Google Fonts; browse by category (Sans, Serif, Display, Handwriting, Mono), download, use as app font; swipe to delete (`googleFonts`)
- ➕ Custom fonts in stories and chat

## General and utilities
- ➕ Download manager: quality, original-size photos, album, duplicate check, parallel downloads, retry, resume, progress button; FFmpeg re-encoding (Instagram already ships ffmpegkit)
- ➕ Media vault: in-app storage with favorites and folders
- ✅ Open web links in Safari (`openLinksInBrowser`)
- ➕ Tappable links in captions; strip tracking from copied links; change the domain in copied links; detect Instagram links
- ➕ Watch lives without joining; toggle live comments
- ➕ Double-tap to skip; confirm scroll-to-top and pull-to-refresh
- ➕ Allow more accounts (raise the account-switcher limit)
- ➕ Clear cache (auto); clear app badge
- ➕ Settings export, import, backup and reset; passcode on settings
- ✅ GRx account: save settings to the grx server and restore them on another install, optional auto-save (`accountAutoSync`)
- ➕ Custom in-app notification style
- ➕ Fix duplicate notifications
- ✅ In-app settings screen (long-press Home tab, or 3-finger long-press anywhere); defaults set to the owner's preferences
- ⛔ Block Apple Attestation, mask device identity, new device fingerprint, custom device ID (evading Instagram's integrity and ban systems, which you excluded)
- ⛔ Fake location (spoofs location data reported to Instagram)
- ⛔ Follow and unfollow rate limiter (exists to support follow/unfollow automation)
- ⛔ Override Instagram's own feature flags ("Use My Flag Values")
