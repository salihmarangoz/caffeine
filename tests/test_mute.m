// Real AppDelegate, fake speakers: "Mute speakers when lid is closed" mutes and gives the sound back.
// Run: ./build.sh test
#import <Cocoa/Cocoa.h>
#import "../AppDelegate.h"

@interface AppDelegate (Test)
- (void)lidChanged;
- (void)evaluate;
- (void)toggleMute:(id)sender;
- (void)applicationWillTerminate:(NSNotification *)note;
@end

static BOOL muted;       // the fake speakers
static int changes;      // times Caffeine muted or unmuted them

@interface QuietDelegate : AppDelegate
@end
@implementation QuietDelegate
- (BOOL)speakersMuted { return muted; }
- (BOOL)setSpeakersMuted:(BOOL)m { muted = m; changes++; return YES; }
@end

static int failures = 0;
static void check(BOOL wantMuted, int wantChanges, const char *what) {
    BOOL ok = muted == wantMuted && changes == wantChanges;
    if(!ok) failures++;
    printf("%s %s: %s, %d changes\n", ok ? "ok  " : "FAIL", what, muted ? "muted" : "sound on", changes);
    changes = 0;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        for(NSString *key in @[@"MuteWhenLidClosed", @"MutedByLid"]) [d removeObjectForKey:key];
        [d setBool:NO forKey:@"PreventLidSleep"];
        [d setInteger:2 forKey:@"DisplaySleep"];
        void (^lid)(BOOL) = ^(BOOL closed) { [d setBool:closed forKey:@"SimulatedLidClosed"]; };
        lid(NO);
        QuietDelegate *a = [[QuietDelegate alloc] init];
        [a setMode:CaffeineModeDisabled];

        lid(YES); [a lidChanged]; check(NO, 0, "off by default, lid closed");
        lid(NO); [a lidChanged]; check(NO, 0, "off by default, lid open");

        [a toggleMute:nil]; check(NO, 0, "turned on, lid open");
        lid(YES); [a lidChanged]; check(YES, 1, "Disabled mode, lid closed");
        [a lidChanged]; [a evaluate]; check(YES, 0, "still closed");
        lid(NO); [a lidChanged]; check(NO, 1, "lid opened");
        [a evaluate]; check(NO, 0, "still open");

        [a activate];
        lid(YES); [a evaluate]; check(YES, 1, "Active mode, closing seen by the timer");
        lid(NO); [a evaluate]; check(NO, 1, "Active mode, opening seen by the timer");

        muted = YES;
        lid(YES); [a lidChanged]; check(YES, 0, "muted by the user before closing");
        lid(NO); [a lidChanged]; check(YES, 0, "stays muted after opening");
        muted = NO;

        lid(YES); [a lidChanged]; check(YES, 1, "lid closed");
        muted = NO;
        [a evaluate]; check(NO, 0, "unmuted by the user behind the closed lid: left alone");
        lid(NO); [a lidChanged]; check(NO, 1, "sound still on after opening");

        lid(YES); [a lidChanged]; check(YES, 1, "lid closed");
        [a toggleMute:nil]; check(NO, 1, "option turned off behind the closed lid");
        [a toggleMute:nil]; check(YES, 1, "option turned on behind the closed lid");

        // A crash or kill behind the closed lid: the next start takes over.
        QuietDelegate *b = [[QuietDelegate alloc] init];
        [b setMode:CaffeineModeDisabled]; check(YES, 0, "restarted, lid still closed");
        lid(NO); [b lidChanged]; check(NO, 1, "restarted, then lid opened");
        lid(YES); [b lidChanged]; check(YES, 1, "lid closed");
        lid(NO);
        QuietDelegate *c = [[QuietDelegate alloc] init];
        [c setMode:CaffeineModeDisabled]; check(NO, 1, "restarted after the lid opened");

        lid(YES); [c lidChanged]; check(YES, 1, "lid closed");
        [c applicationWillTerminate:nil]; check(NO, 1, "quit behind the closed lid");
        [a deactivate];
        [d removeObjectForKey:@"SimulatedLidClosed"];
    }
    printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
    return failures ? 1 : 0;
}
