//
//  PowerConditions.m
//  Caffeine
//

#import "PowerConditions.h"

@implementation PowerConditions

@synthesize noPowerMinutes, dropPercent, belowPercent, since, baseline;

- (id)init {
    self = [super init];
    baseline = -1;
    return self;
}

- (void)reset {
    [since release];
    since = nil;
    baseline = -1;
}

- (NSString *)stopReasonOnBattery:(BOOL)onBattery level:(int)level now:(NSDate *)now {
    if(!onBattery) {
        [self reset];
        return nil;
    }
    if(!since) {
        since = [now retain];
        baseline = level;
    }
    if(noPowerMinutes > 0 && [now timeIntervalSinceDate:since] >= noPowerMinutes * 60)
        return [NSString stringWithFormat:@"no power for %@", [PowerConditions durationTitle:noPowerMinutes]];
    if(dropPercent > 0 && baseline >= 0 && level >= 0 && baseline - level >= dropPercent)
        return [NSString stringWithFormat:@"battery dropped %ld%%", (long)dropPercent];
    if(belowPercent > 0 && level >= 0 && level < belowPercent)
        return [NSString stringWithFormat:@"battery below %ld%%", (long)belowPercent];
    return nil;
}

+ (NSString *)durationTitle:(NSInteger)minutes {
    if(minutes < 60)
        return [NSString stringWithFormat:@"%ld minutes", (long)minutes];
    if(minutes % 60 == 0)
        return minutes == 60 ? @"1 hour" : [NSString stringWithFormat:@"%ld hours", (long)(minutes / 60)];
    return [NSString stringWithFormat:@"%ld h %ld min", (long)(minutes / 60), (long)(minutes % 60)];
}

- (void)dealloc {
    [since release];
    [super dealloc];
}

@end
