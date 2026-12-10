// Drives the real AppDelegate: a timed activation must end in Disabled.
#import <Cocoa/Cocoa.h>
#import "../AppDelegate.h"
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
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
        [d deactivate];
        return (during && !after && saved == 2) ? 0 : 1;
    }
}
