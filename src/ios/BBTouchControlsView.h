#import <UIKit/UIKit.h>
#import <stdint.h>

@class BBTouchControlsView;

@protocol BBTouchControlsDelegate <NSObject>
@optional
- (void)touchControlsDidTogglePause:(BBTouchControlsView *)controls;
- (void)touchControlsDidToggleMute:(BBTouchControlsView *)controls;
@end

/* Matches bb_static_core NES controller bitmask layout */
enum {
    BBNESButtonA      = 0x01,
    BBNESButtonB      = 0x02,
    BBNESButtonSelect = 0x04,
    BBNESButtonStart  = 0x08,
    BBNESButtonUp     = 0x10,
    BBNESButtonDown   = 0x20,
    BBNESButtonLeft   = 0x40,
    BBNESButtonRight  = 0x80
};

@interface BBTouchControlsView : UIView

@property (nonatomic, weak) id<BBTouchControlsDelegate> delegate;
@property (nonatomic, readonly) uint8_t currentButtonsMask;
@property (nonatomic, readonly) CGPoint analogVector;
@property (nonatomic, assign, getter=isPausedState) BOOL pausedState;
@property (nonatomic, assign, getter=isMutedState) BOOL mutedState;

/* Width / height of the emulated video frame; used to reserve landscape side gutters for the pad. */
@property (nonatomic, assign) CGFloat videoAspect;

/* Landscape video rect that leaves left/right gutters for the pad. Shared with the game view controller. */
+ (CGRect)landscapeVideoRectForSize:(CGSize)size aspect:(CGFloat)aspect;

@end
