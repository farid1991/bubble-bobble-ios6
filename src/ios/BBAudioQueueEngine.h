#import <Foundation/Foundation.h>
#import <stdint.h>

@interface BBAudioQueueEngine : NSObject

@property (nonatomic, readonly, getter=isRunning) BOOL running;
@property (nonatomic, assign, getter=isMuted) BOOL muted;

- (BOOL)startWithSampleRate:(double)sampleRate;
- (void)stop;
- (void)clearBuffer;
- (void)enqueueMonoSamples:(const int16_t *)samples count:(NSUInteger)sampleCount;

@end
