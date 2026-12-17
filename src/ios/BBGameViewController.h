#import <UIKit/UIKit.h>

@interface BBGameViewController : UIViewController

@property (nonatomic, assign, getter=isSimulationPaused) BOOL simulationPaused;

- (BOOL)loadExpectedRom;
- (void)shutdownCore;

@end
