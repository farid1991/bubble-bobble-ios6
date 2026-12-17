#import "BBAppDelegate.h"
#import "BBGameViewController.h"
#import <AVFoundation/AVFoundation.h>

@implementation BBAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)launchOptions;

    // Hide status bar for full-screen arcade presentation (iOS 6 API).
    [application setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];

    // Configure audio session for low-latency game playback even when the hardware mute switch is engaged.
    NSError *audioError = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback error:&audioError];
    [session setActive:YES error:&audioError];

    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor blackColor];

    self.gameViewController = [[BBGameViewController alloc] initWithNibName:nil bundle:nil];
    self.window.rootViewController = self.gameViewController;

    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationWillResignActive:(UIApplication *)application {
    (void)application;
    [self.gameViewController setSimulationPaused:YES];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    (void)application;
    [self.gameViewController setSimulationPaused:YES];
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
    (void)application;
    NSError *audioError = nil;
    [[AVAudioSession sharedInstance] setActive:YES error:&audioError];
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    [self.gameViewController setSimulationPaused:NO];
}

- (void)applicationWillTerminate:(UIApplication *)application {
    (void)application;
    [self.gameViewController shutdownCore];
}

@end
