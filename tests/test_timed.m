// Drives the real AppDelegate: a timed activation must end in Disabled.
#import <Cocoa/Cocoa.h>
#import "../AppDelegate.h"
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Other apps hear for how long. The notifications of other running tests arrive here too, so look for ours.
        NSMutableArray *heard = [NSMutableArray array];
        [[NSDistributedNotificationCenter defaultCenter] addObserverForName:@"com.intelliscapesolutions.caffeine.activation"
            object:nil queue:nil usingBlock:^(NSNotification *n) { [heard addObject:[n userInfo][@"duration"]]; }];
        AppDelegate *d = [[AppDelegate alloc] init];
        [d setMode:CaffeineModeDisabled];
        [d activateWithTimeoutDuration:2];
        BOOL during = [d isActive];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3]];
        BOOL after = [d isActive];
        NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:@"Mode"];
        printf("during: %s, after 3 s: %s, saved mode: %ld (2 = Disabled)\n", during ? "active" : "off", after ? "active" : "off", (long)saved);
        [d activateWithTimeoutDuration:0];
        printf("indefinitely: %s\n", [d isActive] ? "active" : "off");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3]];
        printf("indefinitely, 3 s later: %s\n", [d isActive] ? "active" : "off");
        [d activateWithTimeoutDuration:4321];   // already active: the new duration is posted as well
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        BOOL told = [heard containsObject:@2] && [heard containsObject:@4321];
        printf("other apps told 2 s and 4321 s: %s\n", told ? "yes" : "NO");
        [d deactivate];
        return (during && !after && saved == 2 && told) ? 0 : 1;
    }
}
