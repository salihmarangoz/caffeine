// Real AppDelegate: which sleep assertions it holds for each display choice, lid open and closed.
// Run: ./build.sh test
#import <Cocoa/Cocoa.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import "../AppDelegate.h"

@interface AppDelegate (Test)
- (void)lidChanged;
- (NSInteger)displaySleepRequests;
- (BOOL)externalDisplayConnected;
@end

// This process's assertion types, sorted and joined: "PreventUserIdleSystemSleep" etc.
static NSString *held(void) {
    CFDictionaryRef all = NULL;
    NSMutableArray *types = [NSMutableArray array];
    if(IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess && all) {
        NSArray *mine = [(NSDictionary *)all objectForKey:@(getpid())];
        for(NSDictionary *a in mine)
            [types addObject:[a objectForKey:(NSString *)kIOPMAssertionTypeKey]];
        CFRelease(all);
    }
    return [[types sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:NO forKey:@"PreventLidSleep"];
        [d registerDefaults:@{@"DisplaySleep": @1}];
        AppDelegate *a = [[AppDelegate alloc] init];
        [a activate];
        NSString *screenOn = @"PreventUserIdleDisplaySleep UserIsActive", *systemOnly = @"PreventUserIdleSystemSleep";
        NSArray *cases = @[
            @[@0, @NO, screenOn, @"keep display awake, lid open"],
            @[@0, @YES, screenOn, @"keep display awake, lid closed"],
            @[@1, @NO, screenOn, @"allow when lid closed, lid open"],
            @[@1, @YES, systemOnly, @"allow when lid closed, lid closed"],
            @[@2, @NO, systemOnly, @"allow display sleep, lid open"],
            @[@2, @YES, systemOnly, @"allow display sleep, lid closed"],
        ];
        for(NSArray *c in cases) {
            [d setInteger:[c[0] integerValue] forKey:@"DisplaySleep"];
            [d setBool:[c[1] boolValue] forKey:@"SimulatedLidClosed"];
            NSInteger before = [a displaySleepRequests];
            [a lidChanged];
            BOOL slept = [a displaySleepRequests] > before;
            // A closed lid puts the display to sleep, unless "Keep display awake" or an external display.
            BOOL wantSleep = [c[1] boolValue] && [c[0] integerValue] != 0 && ![a externalDisplayConnected];
            BOOL ok = [held() isEqualToString:c[2]] && slept == wantSleep;
            if(!ok) failures++;
            printf("%s %s: %s%s\n", ok ? "ok  " : "FAIL", [c[3] UTF8String], [held() UTF8String],
                   slept ? ", display put to sleep" : "");
        }
        [a deactivate];
        BOOL none = [held() length] == 0;
        if(!none) failures++;
        printf("%s disabled: nothing held\n", none ? "ok  " : "FAIL");
        [d removeObjectForKey:@"SimulatedLidClosed"];
    }
    printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
    return failures ? 1 : 0;
}
