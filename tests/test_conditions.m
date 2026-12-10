// Tests for PowerConditions, the rules of "Conditionally active".
// Run: ./build.sh test

#import <Foundation/Foundation.h>
#import "../PowerConditions.h"

static int failures = 0;

static void expect(NSString *got, NSString *want, NSString *what) {
    BOOL ok = (got == nil && want == nil) || [got isEqualToString:want];
    if(!ok) {
        failures++;
        printf("FAIL %s: got \"%s\", want \"%s\"\n", [what UTF8String],
               got ? [got UTF8String] : "nil (keep awake)", want ? [want UTF8String] : "nil (keep awake)");
    } else {
        printf("ok   %s\n", [what UTF8String]);
    }
}

static PowerConditions *defaults(void) {
    PowerConditions *c = [[[PowerConditions alloc] init] autorelease];
    c.noPowerMinutes = 180;
    c.dropPercent = 50;
    c.belowPercent = 30;
    return c;
}

int main(void) {
    @autoreleasepool {
        NSDate *t0 = [NSDate dateWithTimeIntervalSinceReferenceDate:0];
        NSDate *(^at)(double) = ^(double minutes) { return [t0 dateByAddingTimeInterval:minutes * 60]; };
        PowerConditions *c;

        c = defaults();
        expect([c stopReasonOnBattery:NO level:95 now:t0], nil, @"on power: keep awake");
        expect([c stopReasonOnBattery:NO level:5 now:t0], nil, @"on power with a low battery: keep awake");

        c = defaults();
        expect([c stopReasonOnBattery:YES level:90 now:t0], nil, @"just unplugged: keep awake");
        expect([c stopReasonOnBattery:YES level:80 now:at(179)], nil, @"2 h 59 min on battery: keep awake");
        expect([c stopReasonOnBattery:YES level:80 now:at(180)], @"no power for 3 hours", @"3 h on battery: stop");

        c = defaults();
        [c stopReasonOnBattery:YES level:95 now:t0];
        expect([c stopReasonOnBattery:YES level:46 now:at(30)], nil, @"dropped 49 points: keep awake");
        expect([c stopReasonOnBattery:YES level:45 now:at(31)], @"battery dropped 50%", @"dropped 50 points: stop");

        c = defaults();
        [c stopReasonOnBattery:YES level:40 now:t0];
        expect([c stopReasonOnBattery:YES level:30 now:at(10)], nil, @"at 30%: keep awake");
        expect([c stopReasonOnBattery:YES level:29 now:at(11)], @"battery below 30%", @"below 30%: stop");

        c = defaults();
        expect([c stopReasonOnBattery:YES level:20 now:t0], @"battery below 30%", @"chosen on battery already below 30%: stop at once");

        c = defaults();
        [c stopReasonOnBattery:YES level:90 now:t0];
        expect([c stopReasonOnBattery:YES level:80 now:at(200)], @"no power for 3 hours", @"stopped after 3 h");
        expect([c stopReasonOnBattery:NO level:80 now:at(201)], nil, @"charger back: keep awake");
        expect([c stopReasonOnBattery:YES level:80 now:at(202)], nil, @"unplugged again: counting starts over");
        expect([c stopReasonOnBattery:YES level:80 now:at(202 + 179)], nil, @"second stretch, 2 h 59 min: keep awake");

        c = defaults();
        [c stopReasonOnBattery:YES level:90 now:t0];
        [c reset];
        expect([c stopReasonOnBattery:YES level:41 now:at(240)], nil, @"mode chosen again on battery: new baseline and clock");

        c = defaults();
        c.noPowerMinutes = 0; c.dropPercent = 0; c.belowPercent = 0;
        [c stopReasonOnBattery:YES level:90 now:t0];
        expect([c stopReasonOnBattery:YES level:3 now:at(10000)], nil, @"all conditions off: keep awake");

        c = defaults();
        [c stopReasonOnBattery:YES level:25 now:t0];
        c.belowPercent = 20;
        expect([c stopReasonOnBattery:YES level:25 now:at(1)], nil, @"threshold lowered after stopping: keep awake again");

        c = defaults();
        expect([c stopReasonOnBattery:YES level:-1 now:t0], nil, @"no battery level known: only the clock counts");
        expect([c stopReasonOnBattery:YES level:-1 now:at(180)], @"no power for 3 hours", @"no battery level known: clock still stops");

        expect([PowerConditions durationTitle:15], @"15 minutes", @"title 15 min");
        expect([PowerConditions durationTitle:60], @"1 hour", @"title 1 h");
        expect([PowerConditions durationTitle:180], @"3 hours", @"title 3 h");
        expect([PowerConditions durationTitle:90], @"1 h 30 min", @"title 1.5 h");
    }
    printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
    return failures ? 1 : 0;
}
