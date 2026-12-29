// Real AppDelegate, fake pmset: "Use Low Power Mode when lid is closed" turns it on and puts it back.
// Run: ./build.sh test
#import <Cocoa/Cocoa.h>
#import "../AppDelegate.h"

@interface AppDelegate (Test)
+ (NSDictionary *)lowPowerModesIn:(NSString *)text;
+ (NSString *)setupScriptFor:(NSString *)script user:(NSString *)user asRoot:(BOOL)asRoot;
- (void)lidChanged;
- (void)evaluate;
- (void)toggleLowPower:(id)sender;
- (void)applicationWillTerminate:(NSNotification *)note;
@end

static NSMutableDictionary *modes;   // the fake settings, as lowPowerModes returns them
static int changes, alerts;
static BOOL fails, noSetup, accepts, chargerFails;
static AppDelegate *reenter;         // pmset is slow: the lid notification arrives meanwhile

@interface LowPowerDelegate : AppDelegate
@end
@implementation LowPowerDelegate
- (NSDictionary *)lowPowerModes { return fails ? nil : [[modes copy] autorelease]; }
- (BOOL)setLowPower:(BOOL)on source:(NSString *)source {
    if(noSetup || (chargerFails && [source isEqualToString:@"c"])) return NO;
    if([modes[source] boolValue] != on) changes++;
    modes[source] = @(on);
    if(reenter) [reenter lidChanged];
    return YES;
}
- (BOOL)offerSetup:(NSString *)title { alerts++; if(accepts) noSetup = NO; return accepts; }
@end

static int failures = 0;
static void check(int battery, int charger, int wantChanges, const char *what) {
    BOOL ok = [modes[@"b"] intValue] == battery && [modes[@"c"] intValue] == charger && changes == wantChanges;
    if(!ok) failures++;
    printf("%s %s: battery %d, charger %d, %d changes\n", ok ? "ok  " : "FAIL", what,
           [modes[@"b"] intValue], [modes[@"c"] intValue], changes);
    changes = 0;
}
static void checkThat(BOOL ok, const char *what) {
    if(!ok) failures++;
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
}
static void set(int battery, int charger) { modes[@"b"] = @(battery); modes[@"c"] = @(charger); changes = 0; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        for(NSString *key in @[@"LowPowerWhenLidClosed", @"LowPowerByLid"]) [d removeObjectForKey:key];
        [d setBool:NO forKey:@"PreventLidSleep"];
        [d setInteger:2 forKey:@"DisplaySleep"];
        void (^lid)(BOOL) = ^(BOOL closed) { [d setBool:closed forKey:@"SimulatedLidClosed"]; };
        lid(NO);
        modes = [@{@"b": @0, @"c": @0} mutableCopy];

        NSDictionary *read = [AppDelegate lowPowerModesIn:
            @"Battery Power:\n sleep                1\n lowpowermode         1\nAC Power:\n lowpowermode         0\n womp 1\n"];
        checkThat([read isEqual:(@{@"b": @1, @"c": @0})], "reads pmset -g custom");
        checkThat([AppDelegate lowPowerModesIn:@"AC Power:\n sleep 0\n"] == nil, "a Mac without Low Power Mode");

        LowPowerDelegate *a = [[LowPowerDelegate alloc] init];
        [a setMode:CaffeineModeDisabled];
        lid(YES); [a lidChanged]; check(0, 0, 0, "off by default, lid closed");
        lid(NO); [a lidChanged];

        noSetup = YES;
        [a toggleLowPower:nil];
        checkThat(alerts == 1 && ![d boolForKey:@"LowPowerWhenLidClosed"], "setup offered and cancelled: stays off");
        accepts = YES;
        [a toggleLowPower:nil]; check(0, 0, 0, "setup done, lid open");
        checkThat(alerts == 2 && [d boolForKey:@"LowPowerWhenLidClosed"], "the option is on");

        // The Set Up button's script, without the root part: the path and the user arrive whole.
        NSString *echo = [NSTemporaryDirectory() stringByAppendingPathComponent:@"caffeine \"test\" it's $HOME \\ .sh"];
        [@"#!/bin/sh\nprintf '%s|' \"$0\" \"$@\"\n" writeToFile:echo atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:echo error:NULL];
        NSAppleScript *script = [[NSAppleScript alloc] initWithSource:[AppDelegate setupScriptFor:echo user:@"some.user" asRoot:NO]];
        NSString *said = [[script executeAndReturnError:NULL] stringValue];
        checkThat([said isEqualToString:[echo stringByAppendingString:@"|install|some.user|"]], "the Set Up button's command");
        checkThat([[[NSAppleScript alloc] initWithSource:[AppDelegate setupScriptFor:echo user:@"u" asRoot:YES]] compileAndReturnError:NULL],
                  "the same as root compiles");
        [[NSFileManager defaultManager] removeItemAtPath:echo error:NULL];

        lid(YES); [a lidChanged]; check(1, 1, 2, "Disabled mode, lid closed");
        [a lidChanged]; [a evaluate]; check(1, 1, 0, "still closed");
        lid(NO); [a lidChanged]; check(0, 0, 2, "lid opened");
        [a evaluate]; check(0, 0, 0, "still open");

        set(1, 0);
        lid(YES); [a lidChanged]; check(1, 1, 1, "on battery it was on already, lid closed");
        lid(NO); [a lidChanged]; check(1, 0, 1, "lid opened: battery stays on");
        set(1, 1);
        lid(YES); [a lidChanged]; check(1, 1, 0, "both were on already, lid closed");
        lid(NO); [a lidChanged]; check(1, 1, 0, "lid opened: both stay on");
        set(0, 0);

        lid(YES); [a lidChanged]; changes = 0;
        set(0, 0); [a evaluate]; check(0, 0, 0, "turned off by the user behind the closed lid: left alone");
        LowPowerDelegate *r = [[LowPowerDelegate alloc] init];
        [r setMode:CaffeineModeDisabled]; check(0, 0, 0, "also after a restart");
        lid(NO); [r lidChanged]; [a lidChanged]; check(0, 0, 0, "lid opened");

        noSetup = YES;
        lid(YES); [a lidChanged]; check(0, 0, 0, "lid closed, pmset fails");
        checkThat([d stringForKey:@"LowPowerByLid"] == nil, "nothing to put back");
        noSetup = NO; fails = YES;
        [a evaluate]; check(0, 0, 0, "the settings can't be read");
        fails = NO;
        [a evaluate]; check(1, 1, 2, "turned on at the next try");
        noSetup = YES;
        lid(NO); [a lidChanged]; check(1, 1, 0, "lid opened, pmset fails");
        noSetup = NO;
        [a evaluate]; check(0, 0, 2, "put back at the next try");

        chargerFails = YES;
        lid(YES); [a lidChanged]; check(1, 0, 1, "lid closed, pmset fails for the charger");
        [a evaluate]; check(1, 0, 0, "fails again");
        chargerFails = NO;
        [a evaluate]; check(1, 1, 1, "the charger at the next try");
        lid(NO); [a lidChanged]; check(0, 0, 2, "lid opened: both put back");

        reenter = a;
        lid(YES); [a lidChanged]; check(1, 1, 2, "lid closed, notified again meanwhile");
        lid(NO); [a lidChanged]; check(0, 0, 2, "lid opened, notified again meanwhile");
        reenter = nil;

        lid(YES); [a lidChanged]; check(1, 1, 2, "lid closed");
        [a toggleLowPower:nil]; check(0, 0, 2, "option turned off behind the closed lid");
        [a toggleLowPower:nil]; check(1, 1, 2, "option turned on behind the closed lid");
        lid(NO);
        LowPowerDelegate *b = [[LowPowerDelegate alloc] init];
        [b setMode:CaffeineModeDisabled]; check(0, 0, 2, "killed behind the lid, restarted after it opened");
        lid(YES); [b lidChanged]; check(1, 1, 2, "lid closed");
        [b applicationWillTerminate:nil]; check(0, 0, 2, "quit behind the closed lid");
        [d removeObjectForKey:@"SimulatedLidClosed"];
    }
    printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
    return failures ? 1 : 0;
}
