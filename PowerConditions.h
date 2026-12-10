//
//  PowerConditions.h
//  Caffeine
//
//  The rules of "Conditionally active": while the Mac runs on battery, stop keeping it
//  awake once it has been off power for too long, the battery has dropped too far since
//  the charger was unplugged, or the battery is too low. On power it always keeps awake.
//  Pure logic, no IOKit, so tests can drive it with any power state and clock.
//

#import <Foundation/Foundation.h>

@interface PowerConditions : NSObject {
    NSDate *since;     // start of the current battery stretch (or when the mode was chosen on battery)
    int baseline;      // battery level at that moment, -1 if unknown
}

// 0 turns a condition off.
@property NSInteger noPowerMinutes;
@property NSInteger dropPercent;
@property NSInteger belowPercent;

@property(readonly) NSDate *since;
@property(readonly) int baseline;

// Starts counting afresh: call when the mode is chosen.
- (void)reset;

// Feeds the current power state. Returns nil while the Mac should be kept awake,
// otherwise the reason it shouldn't (e.g. "battery below 30%").
// level is the battery percentage, or -1 if there is no battery.
- (NSString *)stopReasonOnBattery:(BOOL)onBattery level:(int)level now:(NSDate *)now;

// "15 minutes", "1 hour", "3 hours"
+ (NSString *)durationTitle:(NSInteger)minutes;

@end
