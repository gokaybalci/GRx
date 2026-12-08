// Stories page.
#import "../IGT.h"

NSArray<NSDictionary *> *IGTStoriesPage(void) {
    IGTChoices taps = ^{ return @[@[@"menu", @"Show Menu"], @[@"download", @"Download"], @[@"expand", @"Expand"]]; };
    IGTChoices looks = ^{ return @[@[@"default", @"Default"], @[@"blur", @"Blur"], @[@"solid", @"Solid"]]; };
    return @[
        @{ @"title": @"Buttons", @"footer": @"Button Look applies to every IGG button on stories.", @"items": @[
            @{ @"key": @"storyButtons", @"title": @"Action Button", @"default": @YES,
               @"subtitle": @"Download and expand from a button on each story." },
            @{ @"key": @"storyActionTap", @"title": @"Customize Menu", @"default": @"menu", @"choices": taps },
            @{ @"key": @"storyMentionsButton", @"title": @"Mentions Button", @"default": @NO,
               @"subtitle": @"Shows a button on stories with mentioned users count, tap to view mentions" },
            @{ @"key": @"storyButtonLook", @"title": @"Button Look", @"default": @"default", @"choices": looks },
        ] },
        @{ @"title": @"Watching", @"items": @[
            @{ @"key": @"hideStoryComments", @"title": @"Hide Story Comments", @"default": @NO,
               @"subtitle": @"Hides the comments that pop up above the reply bar, and the vibration they make." },
        ] },
        @{ @"title": @"Stickers & Locked Stories", @"items": @[
            @{ @"key": @"showQuizAnswer", @"title": @"Show Quiz Answer", @"default": @YES,
               @"subtitle": @"Stories quizzes will have the correct answer highlighted before answering it" },
            @{ @"key": @"showPollVotes", @"title": @"Show Poll Votes Before Voting", @"default": @YES,
               @"subtitle": @"Stories polls will display the votes count next to each option before voting" },
            @{ @"key": @"unblurRevealStories", @"title": @"Unblur \"Message to Reveal\" Stories", @"default": @YES,
               @"subtitle": @"Unblur stories that require messaging the user before showing it" },
        ] },
        @{ @"title": @"Your Stories", @"items": @[
            @{ @"key": @"storyMusic30", @"title": @"30-Second Music", @"default": @YES,
               @"subtitle": @"Extend max music duration in stories from 15s to 30s." },
            @{ @"key": @"storyGradientText", @"title": @"Gradient Text", @"default": @YES,
               @"subtitle": @"Add a color button to the story text editor and the music sticker editor. Save solid colors and gradients to a library and reuse them." },
            @{ @"key": @"searchStoryViewers", @"title": @"Search Viewers", @"default": @YES,
               @"subtitle": @"Adds a search bar to your story viewers list, loads all viewers and filters them as you type" },
        ] },
        @{ @"title": @"See Also", @"items": @[
            @{ @"title": @"Seen Receipts", @"page": [^{ return IGTPrivacyPage(); } copy],
               @"detail": [^{ return IGTFlag(@"noStorySeen") ? @"Manual" : @"Off"; } copy] },
            @{ @"title": @"Stories Archive", @"page": [^{ return IGTStoriesArchivePage(); } copy] },
            @{ @"title": @"Stories Bar & Cards", @"page": [^{ return IGTAdsPage(); } copy] },
            @{ @"title": @"Confirmations", @"page": [^{ return IGTConfirmationsPage(); } copy] },
        ] },
    ];
}
