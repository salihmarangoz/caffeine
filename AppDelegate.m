//
//  AppDelegate.m
//  Caffeine
//
//  Created by Tomas Franzén on 2006-05-20.
//  Copyright 2006 Lighthead Software. All rights reserved.
//

#import "AppDelegate.h"
#import <CoreServices/CoreServices.h>
#import <ApplicationServices/ApplicationServices.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPM.h>
#import <ServiceManagement/ServiceManagement.h>

static NSString *const ModeKey = @"Mode";
static NSString *const NoPowerKey = @"NoPowerMinutes";
static NSString *const DropKey = @"BatteryDropPercent";
static NSString *const BelowKey = @"BatteryBelowPercent";
static NSString *const LidKey = @"PreventLidSleep";
static NSString *const MuteKey = @"MuteWhenLidClosed";
// Set while the speakers are muted because of the lid, so a restart of Caffeine still unmutes them.
static NSString *const MutedByLidKey = @"MutedByLid";
static NSString *const LowPowerKey = @"LowPowerWhenLidClosed";
// The power sources ("b" battery, "c" charger) whose Low Power Mode is on because of the lid, e.g. "bc".
static NSString *const LowPowerByLidKey = @"LowPowerByLid";
static NSString *const RememberKey = @"RememberMode";
// What Caffeine does with the screen while it keeps the Mac awake.
static NSString *const DisplayKey = @"DisplaySleep";
typedef NS_ENUM(NSInteger, DisplayChoice) {
    DisplayKeepAwake = 0,          // keep the screen on (the original Caffeine)
    DisplaySleepWhenLidClosed = 1, // keep it on while the lid is open (the default)
    DisplaySleepAllowed = 2,       // let it dim and sleep as System Settings say
};
// Testing aids: "battery 72" or "ac" overrides the real power state; a bool overrides the lid state.
static NSString *const SimulatedPowerKey = @"SimulatedPower";
static NSString *const SimulatedLidClosedKey = @"SimulatedLidClosed";

@interface AppDelegate ()
- (void)evaluate;
@end

static void powerSourceChanged(void *context) {
    [(AppDelegate *)context evaluate];
}

static void rootDomainMessage(void *context, io_service_t service, natural_t messageType, void *argument) {
    if(messageType == kIOPMMessageClamshellStateChange)
        [(AppDelegate *)context performSelector:@selector(lidChanged)];
}

@implementation AppDelegate

# pragma mark - Initialization

- (id)init {
	[super init];
	timer = [[NSTimer scheduledTimerWithTimeInterval:10.0 target:self selector:@selector(timer:) userInfo:nil repeats:YES] retain];
	[[NSRunLoop currentRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];   // also while the menu or an alert is open
	webBaseURL = @"https://www.intelliscapesolutions.com/apps/caffeine";
	conditions = [[PowerConditions alloc] init];
	batteryLevel = -1;
	mode = CaffeineModeDisabled;
    
	// Workaround for a bug in Snow Leopard where Caffeine would prevent the computer from going to sleep when another account was active.
	userSessionIsActive = YES;
	[[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(userSessionDidResignActive:) name:NSWorkspaceSessionDidResignActiveNotification object:nil];
	[[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(userSessionDidBecomeActive:) name:NSWorkspaceSessionDidBecomeActiveNotification object:nil];
	[[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(systemDidWake:) name:NSWorkspaceDidWakeNotification object:nil];
	return self;
}

- (void)awakeFromNib {
    menuView = [[LCMenuIconView alloc] initWithFrame:NSZeroRect];
    [menuView setMenu:menu];
    [menu setDelegate:self];
	
    NSUserDefaults * defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary * defaultValues = [NSMutableDictionary dictionary];
    [defaultValues setObject:[NSNumber numberWithBool:NO] forKey:@"SuppressLaunchMessage"];
    [defaultValues setObject:[NSNumber numberWithBool:YES] forKey:@"SendProblemReports"];
    [defaultValues setObject:@(CaffeineModeDisabled) forKey:ModeKey];
    [defaultValues setObject:@180 forKey:NoPowerKey];
    [defaultValues setObject:@50 forKey:DropKey];
    [defaultValues setObject:@30 forKey:BelowKey];
    [defaultValues setObject:@NO forKey:LidKey];
    [defaultValues setObject:@NO forKey:MuteKey];
    [defaultValues setObject:@NO forKey:LowPowerKey];
    [defaultValues setObject:@YES forKey:RememberKey];
    [defaultValues setObject:@(DisplaySleepWhenLidClosed) forKey:DisplayKey];
	[defaults registerDefaults:defaultValues];
    [defaults synchronize];

    [self buildMenu];
    [self tidyPreferencesWindow];

    // Start with lid sleep on; it's turned off again only while Caffeine keeps the Mac awake.
    if([self lidSetupInstalled]) {
        [self setLidSleepDisabled:NO];
    } else if([defaults boolForKey:LidKey]) {
        [defaults setBool:NO forKey:LidKey];  // the setup was removed
    }
    if([defaults boolForKey:LowPowerKey] && ![self lowPowerSetupInstalled])
        [defaults setBool:NO forKey:LowPowerKey];

    powerSourceNotification = IOPSNotificationCreateRunLoopSource(powerSourceChanged, self);
    if(powerSourceNotification)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), powerSourceNotification, kCFRunLoopDefaultMode);
    [self watchLid];
    
    if(![[NSUserDefaults standardUserDefaults] boolForKey:@"SuppressLaunchMessage"]) {
        [self showPreferences:nil];
    }

    // The last mode comes back when "Remember the last Caffeine choice at login" is on (the default).
    NSInteger saved = [defaults boolForKey:RememberKey] ? [defaults integerForKey:ModeKey] : CaffeineModeDisabled;
    if(saved < CaffeineModeActive || saved > CaffeineModeDisabled) saved = CaffeineModeDisabled;
    [self setMode:saved];
}

# pragma mark - Modes

- (void)setMode:(CaffeineMode)newMode {
	[self setMode:newMode timeout:0];
}

- (void)setMode:(CaffeineMode)newMode timeout:(NSTimeInterval)interval {
	if(timeoutTimer) [[timeoutTimer autorelease] invalidate];
	timeoutTimer = nil;
	mode = newMode;
	if(interval > 0) {
		// When the time is up, Caffeine goes Disabled (timeoutReached:).
		timeoutTimer = [[NSTimer scheduledTimerWithTimeInterval:interval target:self selector:@selector(timeoutReached:) userInfo:nil repeats:NO] retain];
		timedMinutes = interval >= 60 ? lround(interval / 60) : -1;   // -1: no menu choice matches
	}
	// A timed activation can't outlive a restart: after one, Caffeine starts Disabled.
	[[NSUserDefaults standardUserDefaults] setInteger:interval > 0 ? CaffeineModeDisabled : mode forKey:ModeKey];
	[conditions reset];
	BOOL wasActive = isActive;
	[self evaluate];
	if(wasActive && isActive) [self postActivation];   // still active, maybe for another duration
}

- (void)activateWithTimeoutDuration:(NSTimeInterval)interval {
	[self setMode:CaffeineModeActive timeout:interval];
}

- (void)activate {
	[self activateWithTimeoutDuration:0];	
}

- (void)deactivate {
	[self setMode:CaffeineModeDisabled];
}

- (IBAction)activateWithTimeout:(id)sender {
	int minutes = [(NSMenuItem*)sender tag];
	int seconds = minutes*60;
	if(seconds == -60) seconds = 2;
	if(minutes)
		[self activateWithTimeoutDuration:seconds];
	else
		[self activate];
}

- (void)chooseMode:(NSMenuItem *)sender {
	if([sender tag] == CaffeineModeActive) {
		// Active honours the default duration from the preferences, as a click on the icon used to.
		NSInteger defaultMinutesDuration = [[NSUserDefaults standardUserDefaults] integerForKey:@"DefaultDuration"];
		if(defaultMinutesDuration) {
			[self activateWithTimeoutDuration:defaultMinutesDuration == -1 ? 2 : defaultMinutesDuration * 60];
			return;
		}
	}
	[self setMode:[sender tag]];
}

- (void)chooseCondition:(NSMenuItem *)sender {
	[[NSUserDefaults standardUserDefaults] setInteger:[sender tag] forKey:[sender representedObject]];
	[self evaluate];
}

- (void)timeoutReached:(NSTimer*)timer {
	[self deactivate];
}

- (BOOL)isActive {
	return isActive;
}

// Decides whether to keep the Mac awake right now, and acts on it.
- (void)evaluate {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[self readPowerState];
	conditions.noPowerMinutes = [defaults integerForKey:NoPowerKey];
	conditions.dropPercent = [defaults integerForKey:DropKey];
	conditions.belowPercent = [defaults integerForKey:BelowKey];

	[stopReason release];
	stopReason = nil;
	BOOL hold;
	if(mode == CaffeineModeActive) {
		hold = YES;
	} else if(mode == CaffeineModeDisabled) {
		hold = NO;
	} else {
		stopReason = [[conditions stopReasonOnBattery:onBattery level:batteryLevel now:[NSDate date]] retain];
		hold = (stopReason == nil);
	}
	[self setHolding:hold];
	[menuView setConditional:(mode == CaffeineModeConditional)];
	[self applyLidSetting];
	[self applyLidMute];
	[self applyLidPower];
}

// Tells other apps for how many seconds Caffeine is active; -1 is indefinitely.
- (void)postActivation {
	NSTimeInterval left = timeoutTimer ? round([[timeoutTimer fireDate] timeIntervalSinceNow]) : -1;
	NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:left], @"duration", nil];
	[[NSDistributedNotificationCenter defaultCenter] postNotificationName:@"com.intelliscapesolutions.caffeine.activation" object:nil userInfo:info];
}

- (void)setHolding:(BOOL)hold {
	if(hold == isActive) return;
	isActive = hold;
	[menuView setActive:isActive];
	if(isActive) {
		[self postActivation];
		[self sendActivityAssertions];
	} else {
		[[NSDistributedNotificationCenter defaultCenter] postNotificationName:@"com.intelliscapesolutions.caffeine.deactivation" object:nil userInfo:nil];
		[self releaseAssertions];
	}
}

# pragma mark - Power State

- (void)readPowerState {
	onBattery = NO;
	batteryLevel = -1;
	CFTypeRef info = IOPSCopyPowerSourcesInfo();
	if(info) {
		CFStringRef providing = IOPSGetProvidingPowerSourceType(info);
		onBattery = providing && CFEqual(providing, CFSTR(kIOPMBatteryPowerKey));
		CFArrayRef list = IOPSCopyPowerSourcesList(info);
		if(list) {
			for(CFIndex i = 0; i < CFArrayGetCount(list); i++) {
				CFDictionaryRef d = IOPSGetPowerSourceDescription(info, CFArrayGetValueAtIndex(list, i));
				if(!d) continue;
				CFStringRef type = CFDictionaryGetValue(d, CFSTR(kIOPSTypeKey));
				if(!type || !CFEqual(type, CFSTR(kIOPSInternalBatteryType))) continue;
				NSNumber *current = (NSNumber *)CFDictionaryGetValue(d, CFSTR(kIOPSCurrentCapacityKey));
				NSNumber *max = (NSNumber *)CFDictionaryGetValue(d, CFSTR(kIOPSMaxCapacityKey));
				if(current && max && [max doubleValue] > 0)
					batteryLevel = (int)lround([current doubleValue] * 100.0 / [max doubleValue]);
				break;
			}
			CFRelease(list);
		}
		CFRelease(info);
	}

	NSString *simulated = [[NSUserDefaults standardUserDefaults] stringForKey:SimulatedPowerKey];
	if([simulated isEqualToString:@"ac"]) {
		onBattery = NO;
	} else if([simulated hasPrefix:@"battery "]) {
		onBattery = YES;
		batteryLevel = [[simulated substringFromIndex:8] intValue];
	}
}

- (void)systemDidWake:(NSNotification *)note {
	[self evaluate];
}

# pragma mark - Lid-Closed Mode

// pmset needs root to change anything; lid-setup.sh installs a sudoers rule for exactly the commands used here.
- (BOOL)runSudo:(NSArray *)arguments {
	NSTask *task = [[[NSTask alloc] init] autorelease];
	[task setLaunchPath:@"/usr/bin/sudo"];
	[task setArguments:[@[@"-n"] arrayByAddingObjectsFromArray:arguments]];
	[task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
	[task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
	[task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
	@try {
		[task launch];
		[task waitUntilExit];
	} @catch (NSException *e) {
		return NO;
	}
	return [task terminationStatus] == 0;
}

// Both checks run the command with the value it already has. "sudo -l" isn't enough: for an
// administrator it also says yes to commands that need a password.
- (BOOL)lidSetupInstalled {
	return [self runSudo:@[@"/usr/bin/pmset", @"-a", @"disablesleep", lidSleepDisabled ? @"1" : @"0"]];
}

- (BOOL)lowPowerSetupInstalled {
	NSNumber *onBatteryPower = [[self lowPowerModes] objectForKey:@"b"];
	return onBatteryPower && [self setLowPower:[onBatteryPower boolValue] source:@"b"];
}

- (BOOL)setLidSleepDisabled:(BOOL)disabled {
	BOOL ok = [self runSudo:@[@"/usr/bin/pmset", @"-a", @"disablesleep", disabled ? @"1" : @"0"]];
	if(ok) lidSleepDisabled = disabled;
	else NSLog(@"Couldn't run pmset -a disablesleep %d", disabled);
	return ok;
}

- (void)applyLidSetting {
	BOOL want = isActive && [[NSUserDefaults standardUserDefaults] boolForKey:LidKey];
	if(want != lidSleepDisabled)
		[self setLidSleepDisabled:want];
}

- (void)toggleLid:(id)sender {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if([defaults boolForKey:LidKey]) {
		[defaults setBool:NO forKey:LidKey];
	} else if([self lidSetupInstalled] || [self offerSetup:@"Lid-closed mode needs a one-time setup"]) {
		[defaults setBool:YES forKey:LidKey];
	} else {
		return;
	}
	[self evaluate];
}

// "Mute speakers when lid is closed" works in every mode: a Mac can also stay awake behind a closed
// lid without Caffeine (an external display). It mutes once, when the lid closes, so whoever unmutes
// the Mac after that is left alone; and it unmutes only what it muted itself. The volume isn't touched.
// What CoreAudio couldn't do or tell is tried again at the next evaluate (every 10 s).
- (void)applyLidMute {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	BOOL quiet = [defaults boolForKey:MuteKey] && [self lidClosed];
	BOOL mutedByLid = [defaults boolForKey:MutedByLidKey];
	if(!quiet && !mutedByLid) {
		quietForLid = NO;
		return;
	}
	[self watchSpeakers];
	int muted = [self speakersMuted];
	if(muted < 0) return;
	if(mutedByLid && !muted) {
		// The user unmuted them: from here on the mute is theirs, also after a restart of Caffeine.
		[defaults removeObjectForKey:MutedByLidKey];
		quietForLid = quiet;
	} else if(quiet && !quietForLid) {
		if(!muted) {
			if(![self setSpeakersMuted:YES]) return;
			[defaults setBool:YES forKey:MutedByLidKey];
		}
		quietForLid = YES;
	} else if(!quiet) {
		if([self setSpeakersMuted:NO])
			[defaults removeObjectForKey:MutedByLidKey];
		quietForLid = NO;
	}
}

// "Use Low Power Mode when lid is closed", in every mode too. macOS keeps the setting apart for battery
// and charger: closing the lid turns on whichever is off, opening it turns exactly those off again, so
// it's as it was before the lid closed, whatever happened behind it.
- (void)applyLidPower {
	if(changingLowPower) return;   // waiting for pmset runs the run loop, which can call this again
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	BOOL want = [defaults boolForKey:LowPowerKey] && [self lidClosed];
	NSString *ours = [defaults stringForKey:LowPowerByLidKey];
	changingLowPower = YES;
	if(want && !lowPowerForLid) {
		if(ours && !lowPowerIncomplete) {
			lowPowerForLid = YES;   // Caffeine was restarted behind the closed lid
		} else {
			NSDictionary *modes = [self lowPowerModes];
			NSMutableString *turnOn = [NSMutableString string];
			for(NSString *source in @[@"b", @"c"])
				if([modes objectForKey:source] && ![[modes objectForKey:source] boolValue]) [turnOn appendString:source];
			lowPowerIncomplete = (modes == nil);
			for(NSUInteger i = 0; i < [turnOn length]; i++) {
				NSString *source = [turnOn substringWithRange:NSMakeRange(i, 1)];
				NSString *before = [defaults stringForKey:LowPowerByLidKey];
				// Saved first: if Caffeine dies halfway, the next start still puts it back.
				if(![before containsString:source])
					[defaults setObject:[before ?: @"" stringByAppendingString:source] forKey:LowPowerByLidKey];
				if([self setLowPower:YES source:source]) continue;
				lowPowerIncomplete = YES;
				if(before) [defaults setObject:before forKey:LowPowerByLidKey];
				else [defaults removeObjectForKey:LowPowerByLidKey];
			}
			lowPowerForLid = !lowPowerIncomplete;
		}
	} else if(!want) {
		[self restoreLowPower];
		lowPowerForLid = lowPowerIncomplete = NO;
	}
	changingLowPower = NO;
}

- (void)restoreLowPower {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSString *ours = [defaults stringForKey:LowPowerByLidKey];
	if(!ours) return;
	BOOL ok = YES;
	for(NSUInteger i = 0; i < [ours length]; i++)
		ok = [self setLowPower:NO source:[ours substringWithRange:NSMakeRange(i, 1)]] && ok;
	if(ok) [defaults removeObjectForKey:LowPowerByLidKey];
}

- (void)toggleLowPower:(id)sender {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if([defaults boolForKey:LowPowerKey]) {
		[defaults setBool:NO forKey:LowPowerKey];
	} else if([self lowPowerSetupInstalled] || [self offerSetup:@"Low Power Mode needs a one-time setup"]) {
		[defaults setBool:YES forKey:LowPowerKey];
	} else {
		return;
	}
	[self evaluate];
}

- (BOOL)setLowPower:(BOOL)on source:(NSString *)source {
	BOOL ok = [self runSudo:@[@"/usr/bin/pmset", [@"-" stringByAppendingString:source], @"lowpowermode", on ? @"1" : @"0"]];
	if(!ok) NSLog(@"Couldn't run pmset -%@ lowpowermode %d", source, on);
	return ok;
}

// {"b": 0 or 1, "c": 0 or 1} from "pmset -g custom", or nil on a Mac without the setting.
- (NSDictionary *)lowPowerModes {
	NSTask *task = [[[NSTask alloc] init] autorelease];
	NSPipe *pipe = [NSPipe pipe];
	[task setLaunchPath:@"/usr/bin/pmset"];
	[task setArguments:@[@"-g", @"custom"]];
	[task setStandardOutput:pipe];
	[task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
	@try { [task launch]; } @catch (NSException *e) { return nil; }
	NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
	NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
	return [AppDelegate lowPowerModesIn:text];
}

+ (NSDictionary *)lowPowerModesIn:(NSString *)text {
	NSMutableDictionary *modes = [NSMutableDictionary dictionary];
	NSString *source = nil;
	for(NSString *line in [text componentsSeparatedByString:@"\n"]) {
		if([line hasSuffix:@"Power:"]) {
			source = [line hasPrefix:@"Battery"] ? @"b" : [line hasPrefix:@"AC"] ? @"c" : nil;
			continue;
		}
		NSString *setting = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		if(source && [setting hasPrefix:@"lowpowermode "])
			[modes setObject:@([[setting substringFromIndex:13] intValue]) forKey:source];
	}
	return [modes count] ? modes : nil;
}

- (void)toggleMute:(id)sender {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults setBool:![defaults boolForKey:MuteKey] forKey:MuteKey];
	[self evaluate];
}

// Offers to run lid-setup.sh; YES once it's done.
- (BOOL)offerSetup:(NSString *)title {
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	[alert setMessageText:title];
	[alert setInformativeText:@"macOS will ask for your password."];
	[alert addButtonWithTitle:@"Set Up"];
	[alert addButtonWithTitle:@"Cancel"];
	[NSApp activateIgnoringOtherApps:YES];
	return [alert runModal] == NSAlertFirstButtonReturn && [self runSetup];
}

// Runs lid-setup.sh as root. macOS shows the password window itself; Caffeine never sees the password.
- (BOOL)runSetup {
	NSString *script = [[NSBundle mainBundle] pathForResource:@"lid-setup" ofType:@"sh"];
	NSString *source = [AppDelegate setupScriptFor:script user:NSUserName() asRoot:YES];
	NSDictionary *error = nil;
	NSAppleScript *appleScript = [[[NSAppleScript alloc] initWithSource:source] autorelease];
	if([appleScript executeAndReturnError:&error]) return YES;
	if([[error objectForKey:NSAppleScriptErrorNumber] intValue] == userCanceledErr) return NO;

	NSLog(@"The setup failed: %@", error);
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	[alert setMessageText:@"The setup didn't work"];
	[alert setInformativeText:[error objectForKey:NSAppleScriptErrorMessage] ?: @""];
	[alert runModal];
	return NO;
}

+ (NSString *)setupScriptFor:(NSString *)script user:(NSString *)user asRoot:(BOOL)asRoot {
	NSString *(^literal)(NSString *) = ^(NSString *text) {
		text = [text stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
		return [NSString stringWithFormat:@"\"%@\"", [text stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
	};
	return [NSString stringWithFormat:@"do shell script (quoted form of %@) & \" install \" & (quoted form of %@)%@",
	        literal(script), literal(user), asRoot ? @" with administrator privileges" : @""];
}

# pragma mark - Menu

- (NSMenuItem *)addItem:(NSString *)title action:(SEL)action tag:(NSInteger)tag to:(NSMenu *)m {
	NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""] autorelease];
	[item setTarget:self];
	[item setTag:tag];
	[m addItem:item];
	return item;
}

- (NSMenuItem *)addConditionItem:(NSString *)title key:(NSString *)key values:(NSArray *)values percent:(BOOL)percent {
	NSMenuItem *item = [self addItem:title action:nil tag:0 to:menu];
	[item setRepresentedObject:title];
	NSMenu *sub = [[[NSMenu alloc] initWithTitle:title] autorelease];
	[sub setAutoenablesItems:NO];
	[[self addItem:@"Off" action:@selector(chooseCondition:) tag:0 to:sub] setRepresentedObject:key];
	[sub addItem:[NSMenuItem separatorItem]];
	for(NSNumber *value in values) {
		NSString *valueTitle = percent ? [NSString stringWithFormat:@"%@%%", value] : [PowerConditions durationTitle:[value integerValue]];
		[[self addItem:valueTitle action:@selector(chooseCondition:) tag:[value integerValue] to:sub] setRepresentedObject:key];
	}
	[item setSubmenu:sub];
	return item;
}

- (void)buildMenu {
	[menu removeAllItems];
	[menu setAutoenablesItems:NO];

	infoMenuItem = [self addItem:@"" action:nil tag:0 to:menu];
	[infoMenuItem setEnabled:NO];
	infoSeparatorItem = [NSMenuItem separatorItem];
	[menu addItem:infoSeparatorItem];

	activeItem = [self addItem:@"Active" action:@selector(chooseMode:) tag:CaffeineModeActive to:menu];
	conditionalItem = [self addItem:@"Conditionally active" action:@selector(chooseMode:) tag:CaffeineModeConditional to:menu];
	disabledItem = [self addItem:@"Disabled" action:@selector(chooseMode:) tag:CaffeineModeDisabled to:menu];
	[menu addItem:[NSMenuItem separatorItem]];

	if (@available(macOS 14.0, *)) {
		[menu addItem:[NSMenuItem sectionHeaderWithTitle:@"Conditions"]];
	} else {
		[[self addItem:@"Conditions" action:nil tag:0 to:menu] setEnabled:NO];
	}
	noPowerItem = [self addConditionItem:@"No power for" key:NoPowerKey
	                              values:@[@15, @30, @60, @120, @180, @240, @360, @480] percent:NO];
	dropItem = [self addConditionItem:@"Battery drops by" key:DropKey
	                           values:@[@10, @20, @30, @40, @50, @60, @70, @80, @90] percent:YES];
	belowItem = [self addConditionItem:@"Battery below" key:BelowKey
	                            values:@[@10, @15, @20, @25, @30, @40, @50, @60, @70, @80, @90] percent:YES];
	[menu addItem:[NSMenuItem separatorItem]];

	lidItem = [self addItem:@"Prevent sleep when lid is closed" action:@selector(toggleLid:) tag:0 to:menu];
	muteItem = [self addItem:@"Mute speakers when lid is closed" action:@selector(toggleMute:) tag:0 to:menu];
	lowPowerItem = [self addItem:@"Use Low Power Mode when lid is closed" action:@selector(toggleLowPower:) tag:0 to:menu];
	[lowPowerItem setHidden:![[self lowPowerModes] objectForKey:@"b"]];   // no battery, no lid
	[menu addItem:[NSMenuItem separatorItem]];
	displayAwakeItem = [self addItem:@"Keep display awake all the time" action:@selector(chooseDisplay:) tag:DisplayKeepAwake to:menu];
	displayLidItem = [self addItem:@"Keep display awake when lid is open" action:@selector(chooseDisplay:) tag:DisplaySleepWhenLidClosed to:menu];
	displaySleepItem = [self addItem:@"Allow display sleep" action:@selector(chooseDisplay:) tag:DisplaySleepAllowed to:menu];
	[menu addItem:[NSMenuItem separatorItem]];

	NSMenuItem *activeFor = [self addItem:@"Active for" action:nil tag:0 to:menu];
	[activeFor setRepresentedObject:@"Active for"];
	activeForItem = activeFor;
	NSMenu *durations = [[[NSMenu alloc] initWithTitle:@"Active for"] autorelease];
	[durations setAutoenablesItems:NO];
	[self addItem:@"Indefinitely" action:@selector(activateWithTimeout:) tag:0 to:durations];
	[durations addItem:[NSMenuItem separatorItem]];
	for(NSNumber *minutes in @[@5, @10, @15, @30, @60, @120, @300])
		[self addItem:[PowerConditions durationTitle:[minutes integerValue]] action:@selector(activateWithTimeout:) tag:[minutes integerValue] to:durations];
	[activeFor setSubmenu:durations];

	[self addItem:@"Preferences…" action:@selector(showPreferences:) tag:0 to:menu];
	[self addItem:@"About Caffeine" action:@selector(showAbout:) tag:0 to:menu];
	NSMenuItem *quit = [self addItem:@"Quit" action:@selector(terminate:) tag:0 to:menu];
	[quit setTarget:NSApp];
	[quit setKeyEquivalent:@"q"];
}

// "No power for          3 hours": the value right-aligned and dimmed, like the mockup.
// The item's plain title is its representedObject; a nil value shows only that.
- (void)setItem:(NSMenuItem *)item value:(NSString *)valueTitle {
	NSString *title = [item representedObject];
	if(!valueTitle) {
		[item setAttributedTitle:nil];
		[item setTitle:title];
		return;
	}
	NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
	[style setTabStops:@[[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentRight location:230 options:@{}] autorelease]]];
	NSDictionary *attributes = @{NSFontAttributeName: [NSFont menuFontOfSize:0], NSParagraphStyleAttributeName: style};
	NSMutableAttributedString *text = [[[NSMutableAttributedString alloc]
		initWithString:[NSString stringWithFormat:@"%@\t%@", title, valueTitle] attributes:attributes] autorelease];
	[text addAttribute:NSForegroundColorAttributeName value:[NSColor secondaryLabelColor]
	             range:NSMakeRange([title length] + 1, [valueTitle length])];
	[item setAttributedTitle:text];
}

// Puts the check mark on the submenu item whose tag is value (none if no item has it).
- (void)checkChoice:(NSInteger)value in:(NSMenuItem *)item {
	for(NSMenuItem *choice in [[item submenu] itemArray])
		[choice setState:(![choice isSeparatorItem] && [choice tag] == value) ? NSControlStateValueOn : NSControlStateValueOff];
}

- (void)setConditionTitle:(NSMenuItem *)item value:(NSInteger)value percent:(BOOL)percent {
	[self setItem:item value:value == 0 ? @"Off"
		: percent ? [NSString stringWithFormat:@"%ld%%", (long)value] : [PowerConditions durationTitle:value]];
	[self checkChoice:value in:item];
}

// "42 min left", "1 h 5 min left", "30 s left"
- (NSString *)timeLeft:(NSTimeInterval)seconds {
	if(seconds < 60) return [NSString stringWithFormat:@"%d s left", MAX(0, (int)ceil(seconds))];
	int minutes = (int)ceil(seconds / 60);
	if(minutes < 60) return [NSString stringWithFormat:@"%d min left", minutes];
	if(minutes % 60 == 0) return [NSString stringWithFormat:@"%d h left", minutes / 60];
	return [NSString stringWithFormat:@"%d h %d min left", minutes / 60, minutes % 60];
}

- (NSString *)shortDuration:(NSTimeInterval)seconds {
	int minutes = (int)(seconds / 60);
	if(minutes < 60) return [NSString stringWithFormat:@"%d min", minutes];
	return [NSString stringWithFormat:@"%d h %d min", minutes / 60, minutes % 60];
}

- (void)menuNeedsUpdate:(NSMenu *)m {
	if(m != menu) return;
	[self evaluate];
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

	NSString *info = nil;
	if(mode == CaffeineModeActive) {
		info = @"Caffeine is active";   // the time left, if any, is next to "Active for"
	} else if(mode == CaffeineModeConditional) {
		if(stopReason)
			info = [NSString stringWithFormat:@"Not keeping awake · %@", stopReason];
		else if(onBattery && [conditions since])
			info = [NSString stringWithFormat:@"Keeping awake · on battery %@", [self shortDuration:-[[conditions since] timeIntervalSinceNow]]];
		else
			info = @"Keeping awake · on power";
	}
	[infoMenuItem setHidden:(info == nil)];
	[infoSeparatorItem setHidden:(info == nil)];
	if(info) [infoMenuItem setTitle:info];

	[activeItem setState:mode == CaffeineModeActive ? NSControlStateValueOn : NSControlStateValueOff];
	[conditionalItem setState:mode == CaffeineModeConditional ? NSControlStateValueOn : NSControlStateValueOff];
	[disabledItem setState:mode == CaffeineModeDisabled ? NSControlStateValueOn : NSControlStateValueOff];
	[self setConditionTitle:noPowerItem value:[defaults integerForKey:NoPowerKey] percent:NO];
	[self setConditionTitle:dropItem value:[defaults integerForKey:DropKey] percent:YES];
	[self setConditionTitle:belowItem value:[defaults integerForKey:BelowKey] percent:YES];
	[lidItem setState:[defaults boolForKey:LidKey] ? NSControlStateValueOn : NSControlStateValueOff];
	[muteItem setState:[defaults boolForKey:MuteKey] ? NSControlStateValueOn : NSControlStateValueOff];
	[lowPowerItem setState:[defaults boolForKey:LowPowerKey] ? NSControlStateValueOn : NSControlStateValueOff];
	NSInteger display = [defaults integerForKey:DisplayKey];
	for(NSMenuItem *item in @[displayAwakeItem, displayLidItem, displaySleepItem])
		[item setState:[item tag] == display ? NSControlStateValueOn : NSControlStateValueOff];

	BOOL timed = (mode == CaffeineModeActive && timeoutTimer);
	[self setItem:activeForItem value:timed ? [self timeLeft:[[timeoutTimer fireDate] timeIntervalSinceNow]] : nil];
	[self checkChoice:timed ? timedMinutes : (mode == CaffeineModeActive ? 0 : -2) in:activeForItem];
}

// The preferences window comes from the original nib. A click now opens the menu; the login
// checkbox becomes "Start Caffeine on startup", and "Activate Caffeine at launch" becomes
// "Remember the last Caffeine choice at login" (on by default; off, Caffeine starts Disabled).
- (void)tidyPreferencesWindow {
	for(NSView *view in [[firstTimeWindow contentView] subviews]) {
		if([view isKindOfClass:[NSButton class]]) {
			NSButton *button = (NSButton *)view;
			if([[button title] isEqualToString:@"Automatically start Caffeine at login"]) {
				[button setTitle:@"Start Caffeine on startup"];
				[button sizeToFit];
			} else if([[button title] isEqualToString:@"Activate Caffeine at launch"]) {
				[button unbind:NSValueBinding];
				[button bind:NSValueBinding toObject:[NSUserDefaultsController sharedUserDefaultsController]
				 withKeyPath:[@"values." stringByAppendingString:RememberKey] options:nil];
				[button setTitle:@"Remember the last Caffeine choice at login"];
				[button sizeToFit];
			}
		}
		if([view isKindOfClass:[NSTextField class]] && [[(NSTextField *)view stringValue] hasPrefix:@"Right-click"])
			[(NSTextField *)view setStringValue:@"Click the menu bar icon to show the Caffeine menu."];
	}
}

# pragma mark - Core Functionality

// When the display may sleep, Caffeine only keeps the system awake: the screen dims and sleeps
// as System Settings say. Otherwise, as in the original Caffeine, it also keeps the screen on and
// tells macOS the user is active (no screen saver, no lock).
- (BOOL)displayMaySleep {
    NSInteger display = [[NSUserDefaults standardUserDefaults] integerForKey:DisplayKey];
    return display == DisplaySleepAllowed || (display == DisplaySleepWhenLidClosed && [self lidClosed]);
}

- (void)sendActivityAssertions {
    CFStringRef assertionReason = CFSTR("Caffeine is Active");
    BOOL allowDisplaySleep = [self displayMaySleep];

    if(allowDisplaySleep) {
        if(previousActivityAssertion) {
            IOPMAssertionRelease(previousActivityAssertion);
            previousActivityAssertion = 0;
        }
    } else {
        IOPMAssertionID activityAssertionID;
        IOReturn activityResult = IOPMAssertionDeclareUserActivity(assertionReason, kIOPMUserActiveLocal, &activityAssertionID);
        if(activityResult == kIOReturnSuccess) {
            if(previousActivityAssertion) {
                IOPMAssertionRelease(previousActivityAssertion);
            }
            previousActivityAssertion = activityAssertionID;
        }else{
            NSLog(@"Failed to create activity assertion");
        }
    }
    
    CFStringRef type = allowDisplaySleep ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep;
    IOPMAssertionID preventIdleAssertionID;
    IOReturn idleResult = IOPMAssertionCreateWithDescription(type, assertionReason, NULL, NULL, NULL, 0, NULL, &preventIdleAssertionID );
    if(idleResult == kIOReturnSuccess) {
        if(previousIdleAssertion) {
            IOPMAssertionRelease(previousIdleAssertion);
        }
        previousIdleAssertion = preventIdleAssertionID;
    }else{
        NSLog(@"Failed to create idle assertion");
    }
}

- (void)releaseAssertions {
    if(previousActivityAssertion) {
        IOPMAssertionRelease(previousActivityAssertion);
        previousActivityAssertion = 0;
    }
    if(previousIdleAssertion) {
        IOPMAssertionRelease(previousIdleAssertion);
        previousIdleAssertion = 0;
    }
}

- (void)chooseDisplay:(NSMenuItem *)sender {
    [[NSUserDefaults standardUserDefaults] setInteger:[sender tag] forKey:DisplayKey];
    if(isActive)
        [self sendActivityAssertions];   // replaces the held assertions with the right kind
}

# pragma mark - Lid State

- (BOOL)lidClosed {
    id simulated = [[NSUserDefaults standardUserDefaults] objectForKey:SimulatedLidClosedKey];
    if(simulated) return [simulated boolValue];
    io_service_t root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    if(!root) return NO;
    CFTypeRef state = IORegistryEntryCreateCFProperty(root, CFSTR(kAppleClamshellStateKey), kCFAllocatorDefault, 0);
    IOObjectRelease(root);
    BOOL closed = state && CFGetTypeID(state) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)state);
    if(state) CFRelease(state);
    return closed;
}

// Lid open or closed: switch between keeping the display on and letting it sleep at once, not at
// the next 10 s refresh (which is skipped while the screen is locked).
- (void)watchLid {
    io_service_t root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    if(!root) return;
    rootDomainPort = IONotificationPortCreate(kIOMainPortDefault);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(rootDomainPort), kCFRunLoopCommonModes);
    if(IOServiceAddInterestNotification(rootDomainPort, root, kIOGeneralInterest, rootDomainMessage, self, &clamshellNotifier) != KERN_SUCCESS)
        NSLog(@"Couldn't watch the lid");
    IOObjectRelease(root);
}

- (void)lidChanged {
    [self applyLidMute];
    if(isActive) {
        [self sendActivityAssertions];
        if([self shouldSleepDisplayForClosedLid])
            [self sleepDisplayNow];
    }
    [self applyLidPower];   // last: pmset takes a moment
}

// With lid sleep turned off (pmset disablesleep 1), macOS can leave the built-in screen lit behind
// a closed lid. So when the lid closes, Caffeine puts the display to sleep itself, unless the user
// chose "Keep display awake all the time" or an external display is in use (closed-lid work on a monitor).
- (BOOL)shouldSleepDisplayForClosedLid {
    return isActive && [self lidClosed]
        && [[NSUserDefaults standardUserDefaults] integerForKey:DisplayKey] != DisplayKeepAwake
        && ![self externalDisplayConnected];
}

- (BOOL)externalDisplayConnected {
    CGDirectDisplayID displays[16];
    uint32_t count = 0;
    if(CGGetOnlineDisplayList(16, displays, &count) != kCGErrorSuccess) return NO;
    for(uint32_t i = 0; i < count; i++)
        if(!CGDisplayIsBuiltin(displays[i])) return YES;
    return NO;
}

- (void)sleepDisplayNow {
    displaySleepRequests++;
    if([[NSUserDefaults standardUserDefaults] objectForKey:SimulatedLidClosedKey]) return;   // a test: leave the screen alone
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/usr/bin/pmset"];
    [task setArguments:@[@"displaysleepnow"]];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try { [task launch]; } @catch (NSException *e) { NSLog(@"Couldn't run pmset displaysleepnow"); }
}

- (NSInteger)displaySleepRequests {
    return displaySleepRequests;
}

# pragma mark - Speakers

// The Mac's own speakers, or kAudioObjectUnknown. Headphones, Bluetooth and displays are devices of
// their own, so sound there goes on; and if one of them disconnects, the speakers are already muted.
- (AudioObjectID)builtInSpeakers {
    AudioObjectPropertyAddress address = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, NULL, &size) != noErr || size == 0) return kAudioObjectUnknown;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    AudioObjectID *devices = [data mutableBytes];
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, devices) != noErr) return kAudioObjectUnknown;
    for(UInt32 i = 0; i < size / sizeof(AudioObjectID); i++) {
        AudioObjectPropertyAddress transportAddress = {kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        UInt32 transport = 0, length = sizeof(transport);
        if(AudioObjectGetPropertyData(devices[i], &transportAddress, 0, NULL, &length, &transport) != noErr
           || transport != kAudioDeviceTransportTypeBuiltIn) continue;
        AudioObjectPropertyAddress sourceAddress = {kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain};
        UInt32 source = 0;
        length = sizeof(source);
        if(AudioObjectGetPropertyData(devices[i], &sourceAddress, 0, NULL, &length, &source) == noErr
           && source == 'ispk') return devices[i];   // internal speaker
    }
    return kAudioObjectUnknown;
}

static const AudioObjectPropertyAddress muteAddress = {kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain};

// Hear at once when someone unmutes the speakers behind the closed lid: unmuted and muted again
// between two 10 s refreshes, the mute would still look like Caffeine's own.
- (void)watchSpeakers {
    AudioObjectID speakers = [self builtInSpeakers];
    if(speakers == kAudioObjectUnknown || speakers == watchedSpeakers) return;
    if(AudioObjectAddPropertyListenerBlock(speakers, &muteAddress, dispatch_get_main_queue(),
        ^(UInt32 count, const AudioObjectPropertyAddress *addresses) { [self applyLidMute]; }) == noErr)
        watchedSpeakers = speakers;
}

// 1 muted, 0 not muted, -1 unknown (no such speakers, or CoreAudio couldn't tell).
- (int)speakersMuted {
    UInt32 muted = 0, size = sizeof(muted);
    AudioObjectID speakers = [self builtInSpeakers];
    if(speakers == kAudioObjectUnknown
       || AudioObjectGetPropertyData(speakers, &muteAddress, 0, NULL, &size, &muted) != noErr) return -1;
    return muted ? 1 : 0;
}

- (BOOL)setSpeakersMuted:(BOOL)muted {
    UInt32 value = muted ? 1 : 0;
    AudioObjectID speakers = [self builtInSpeakers];
    if(speakers != kAudioObjectUnknown
       && AudioObjectSetPropertyData(speakers, &muteAddress, 0, NULL, sizeof(value), &value) == noErr) return YES;
    NSLog(@"Couldn't %@ the speakers", muted ? @"mute" : @"unmute");
    return NO;
}

- (void)timer:(NSTimer*)timer {
    [self evaluate];
    if(isActive && ![self screensaverIsRunning] && userSessionIsActive) {
        [self sendActivityAssertions];
    }
}

- (void)userSessionDidResignActive:(NSNotification *)note {
    userSessionIsActive = NO;
}

- (void)userSessionDidBecomeActive:(NSNotification *)note {
    userSessionIsActive = YES;
}

- (BOOL)screensaverIsRunning {
    NSString *activeAppID = [[[NSWorkspace sharedWorkspace] activeApplication] objectForKey:@"NSApplicationBundleIdentifier"];
    NSArray *bundleIDs = [NSArray arrayWithObjects:@"com.apple.ScreenSaver.Engine", @"com.apple.loginwindow", nil];
    return activeAppID && [bundleIDs containsObject:activeAppID];
}

- (LSSharedFileListItemRef)applicationItemInList:(LSSharedFileListRef)list {
	NSString *appPath = [[NSBundle mainBundle] bundlePath];
	
	NSArray *items = (id)LSSharedFileListCopySnapshot(list, NULL);
	for(id item in items) {    
		LSSharedFileListItemRef itemRef = (LSSharedFileListItemRef)item;
		CFURLRef URL = NULL;
		if(LSSharedFileListItemResolve(itemRef, 0, &URL, NULL)) continue;
		
		BOOL matches = [[(NSURL*)URL path] isEqual:appPath];
		CFRelease(URL);
		if(matches)
			return itemRef;
	}
	CFRelease(items);
	return NULL;
}

// The "Start Caffeine on startup" checkbox is bound to this key: Caffeine as a login item.
- (BOOL)startsAtLogin {
	if (@available(macOS 13.0, *))
		return [[SMAppService mainAppService] status] == SMAppServiceStatusEnabled;
	LSSharedFileListRef loginItems = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
	LSSharedFileListItemRef item = [self applicationItemInList:loginItems];
	BOOL starts = (item != NULL);
	if(item) CFRelease(item);
	CFRelease(loginItems);
	return starts;
}

- (void)setStartsAtLogin:(BOOL)start {
	if(start == [self startsAtLogin]) return;

	if (@available(macOS 13.0, *)) {
		NSError *error = nil;
		BOOL ok = start ? [[SMAppService mainAppService] registerAndReturnError:&error]
		                : [[SMAppService mainAppService] unregisterAndReturnError:&error];
		if(!ok) NSLog(@"Couldn't %@ the login item: %@", start ? @"add" : @"remove", error);
		return;
	}
	
	LSSharedFileListRef loginItems = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
	
	if(start) {
		NSString *appPath = [[NSBundle mainBundle] bundlePath];
		CFURLRef appURL = CFURLCreateWithFileSystemPath(NULL, (CFStringRef)appPath, kCFURLPOSIXPathStyle, YES);
		LSSharedFileListInsertItemURL(loginItems, kLSSharedFileListItemLast, NULL, NULL, appURL, NULL, NULL);
		CFRelease(appURL);
	}else{
		LSSharedFileListItemRef item = [self applicationItemInList:loginItems];
		if(item) {
			LSSharedFileListItemRemove(loginItems, item);
			CFRelease(item);
		}
			
	}
	
	CFRelease(loginItems);
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)theApplication hasVisibleWindows:(BOOL)flag {
	[self showPreferences:nil];
	return NO;
}

# pragma mark - Application Lifecycle Events

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {

}

// Power assertions need no Accessibility permission, so Caffeine no longer asks for it.
- (void)applicationDidBecomeActive:(NSNotification *)aNotification {
}

- (void)applicationWillTerminate:(NSNotification *)aNotification {
    [self setHolding:NO];
    if(lidSleepDisabled)
        [self setLidSleepDisabled:NO];
    if([[NSUserDefaults standardUserDefaults] boolForKey:MutedByLidKey] && [self setSpeakersMuted:NO])
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:MutedByLidKey];
    [self restoreLowPower];
}

# pragma mark - Launch & About Windows

- (IBAction)showAbout:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [NSApp orderFrontStandardAboutPanel:self];
}

- (IBAction)showPreferences:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [firstTimeWindow setBackgroundColor:[NSColor windowBackgroundColor]];
    [firstTimeWindow center];
    [firstTimeWindow makeKeyAndOrderFront:sender];
}

# pragma mark - Help & Feedback Window Utility Methods

// Help and feedback for this fork go to its GitHub issues, not to IntelliScape (Donate still goes there).
static NSString *const ForkIssuesURL = @"https://github.com/salihmarangoz/caffeine/issues";

-(IBAction)launchHelpCenter:(id)sender {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:ForkIssuesURL]];
}

-(IBAction)launchSupport:(id)sender {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:ForkIssuesURL]];
}

-(IBAction)launchFeedback:(id)sender {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:ForkIssuesURL]];
}

// One web view per window: a new one at every visit piled up, each with a process of its own.
- (WKWebView *)webViewInWindow:(NSWindow *)window {
    NSView *content = [window contentView];
    for(NSView *view in [content subviews])
        if([view isKindOfClass:[WKWebView class]]) return (WKWebView *)view;
    WKWebView *webView = [[[WKWebView alloc] initWithFrame:[content bounds]] autorelease];
    [content addSubview:webView];
    return webView;
}

-(IBAction)launchDonate:(id)sender {
    NSURL *nsurl=[NSURL URLWithString:[NSString stringWithFormat:@"%@%@", webBaseURL, @"/donate"]];
    if (NSClassFromString(@"WKWebView")) {
        NSURLRequest *nsrequest=[NSURLRequest requestWithURL:nsurl];
        [[self webViewInWindow:donateWindow] loadRequest:nsrequest];
        [donateWindow center];
        [donateWindow setIsVisible:YES];
        [donateWindow makeKeyAndOrderFront:nil];
    }else{
        [[NSWorkspace sharedWorkspace] openURL:nsurl];
    }
}

-(IBAction)showProblemReportInfoPopoverButton:(id)sender {
    [problemReportInfoPopover showRelativeToRect:[sender bounds] ofView:sender preferredEdge:NSMinYEdge];
}

# pragma mark - Maintenance & Memory Management

- (void)dealloc {
    if(powerSourceNotification) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), powerSourceNotification, kCFRunLoopDefaultMode);
        CFRelease(powerSourceNotification);
    }
    [conditions release];
    [stopReason release];
    [timer invalidate];
    [timer release];
    [menuView release];
    [timeoutTimer release];
    [super dealloc];
}

@end
