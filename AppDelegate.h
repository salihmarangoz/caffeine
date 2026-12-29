//
//  AppDelegate.h
//  Caffeine
//
//  Created by Tomas Franzén on 2006-05-20.
//  Copyright 2006 Lighthead Software. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <CoreAudio/CoreAudio.h>
#import "LCMenuIconView.h"
#import "ISToggleSwitch.h"
#import "PowerConditions.h"

// Workaround for bug in 64-bit SDK
#ifndef __POWER__
enum {
	OverallAct                    = 0,    /* Delays idle sleep by small amount                 */
	UsrActivity                   = 1,    /* Delays idle sleep and dimming by timeout time          */
	NetActivity                   = 2,    /* Delays idle sleep and power cycling by small amount         */
	HDActivity                    = 3,    /* Delays hard drive spindown and idle sleep by small amount  */
	IdleActivity                  = 4     /* Delays idle sleep by timeout time                 */
};

extern OSErr UpdateSystemActivity(UInt8 activity);
#endif

// What the user chose in the menu. Saved as the "Mode" default, so it survives a restart.
typedef NS_ENUM(NSInteger, CaffeineMode) {
    CaffeineModeActive = 0,        // keep the Mac awake
    CaffeineModeConditional = 1,   // keep it awake until a battery condition hits
    CaffeineModeDisabled = 2,      // let it sleep
};

@interface AppDelegate : NSObject <NSMenuDelegate> {
	BOOL isActive;                 // keeping the Mac awake right now
	BOOL userSessionIsActive;
	NSTimer *timer;
	NSTimer *timeoutTimer;

	CaffeineMode mode;
	PowerConditions *conditions;
	NSString *stopReason;          // why Conditionally active isn't keeping the Mac awake, or nil
	BOOL onBattery;
	int batteryLevel;
	BOOL lidSleepDisabled;         // what we last set with pmset disablesleep
	BOOL quietForLid;              // the lid is closed and "Mute speakers when lid is closed" is on
	BOOL lowPowerForLid;           // the same for "Use Low Power Mode when lid is closed"
	BOOL lowPowerIncomplete;       // pmset failed for a power source; the next evaluate tries again
	BOOL changingLowPower;
	AudioObjectID watchedSpeakers; // whose mute changes call applyLidMute
	CFRunLoopSourceRef powerSourceNotification;

	NSMenuItem *activeItem, *conditionalItem, *disabledItem;
	NSMenuItem *noPowerItem, *dropItem, *belowItem, *lidItem, *muteItem, *lowPowerItem;
	NSMenuItem *displayAwakeItem, *displayLidItem, *displaySleepItem;
	IONotificationPortRef rootDomainPort;
	io_object_t clamshellNotifier;
	NSInteger displaySleepRequests;  // times the lid made Caffeine put the display to sleep (tests read it)
	NSMenuItem *activeForItem;
	NSInteger timedMinutes;         // the "Active for" choice while its timer runs

	LCMenuIconView *menuView;
	IBOutlet NSMenu *menu;
	IBOutlet NSWindow *firstTimeWindow;
	IBOutlet NSMenuItem *infoMenuItem;
	IBOutlet NSMenuItem *infoSeparatorItem;

    IBOutlet NSWindow *helpCenterWindow;
    IBOutlet NSWindow *feedbackWindow;
    IBOutlet NSWindow *donateWindow;

    IBOutlet ISToggleSwitch *problemReportSwitch;
    IBOutlet NSPopover *problemReportInfoPopover;
    IBOutlet NSButton *problemReportInfoPopoverButton;

    NSString *webBaseURL;
    IOPMAssertionID previousActivityAssertion;
    IOPMAssertionID previousIdleAssertion;
}

- (IBAction)showAbout:(id)sender;
- (IBAction)showPreferences:(id)sender;
- (IBAction)activateWithTimeout:(id)sender;

- (void)activateWithTimeoutDuration:(NSTimeInterval)interval;
- (void)activate;
- (void)deactivate;
- (BOOL)isActive;
- (void)setMode:(CaffeineMode)newMode;

- (void)userSessionDidResignActive:(NSNotification *)note;
- (void)userSessionDidBecomeActive:(NSNotification *)note;

-(IBAction)launchHelpCenter:(id)sender;
-(IBAction)launchSupport:(id)sender;
-(IBAction)launchFeedback:(id)sender;
-(IBAction)launchDonate:(id)sender;
-(IBAction)showProblemReportInfoPopoverButton:(id)sender;

@end
