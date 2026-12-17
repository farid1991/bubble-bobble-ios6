#import "BBAudioQueueEngine.h"
#import <AudioToolbox/AudioToolbox.h>
#import <pthread.h>
#import <string.h>

enum {
    kBBAudioBufferCount = 3,
    kBBAudioFramesPerBuffer = 1024,
    kBBAudioRingCapacity = 16384
};

@interface BBAudioQueueEngine () {
    AudioQueueRef _audioQueue;
    AudioQueueBufferRef _buffers[kBBAudioBufferCount];
    int16_t _ring[kBBAudioRingCapacity];
    NSUInteger _readIndex;
    NSUInteger _writeIndex;
    NSUInteger _queuedSamples;
    pthread_mutex_t _mutex;
    BOOL _mutexInitialized;
    BOOL _running;
}

- (void)fillAudioBuffer:(AudioQueueBufferRef)buffer;

@end

static void BBAudioQueueOutputCallback(void *inUserData,
                                       AudioQueueRef inAQ,
                                       AudioQueueBufferRef inBuffer) {
    (void)inAQ;
    BBAudioQueueEngine *engine = (__bridge BBAudioQueueEngine *)inUserData;
    if (!engine || !engine.isRunning) {
        memset(inBuffer->mAudioData, 0, inBuffer->mAudioDataBytesCapacity);
        inBuffer->mAudioDataByteSize = inBuffer->mAudioDataBytesCapacity;
        return;
    }
    [engine fillAudioBuffer:inBuffer];
    AudioQueueEnqueueBuffer(inAQ, inBuffer, 0, NULL);
}

@implementation BBAudioQueueEngine

@synthesize running = _running;
@synthesize muted = _muted;

- (instancetype)init {
    self = [super init];
    if (self) {
        if (pthread_mutex_init(&_mutex, NULL) == 0) {
            _mutexInitialized = YES;
        }
    }
    return self;
}

- (void)dealloc {
    [self stop];
    if (_mutexInitialized) {
        pthread_mutex_destroy(&_mutex);
        _mutexInitialized = NO;
    }
}

- (BOOL)startWithSampleRate:(double)sampleRate {
    if (_running) {
        return YES;
    }

    AudioStreamBasicDescription format;
    memset(&format, 0, sizeof(format));
    format.mSampleRate = sampleRate > 0.0 ? sampleRate : 48000.0;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    format.mFramesPerPacket = 1;
    format.mChannelsPerFrame = 1;
    format.mBitsPerChannel = 16;
    format.mBytesPerPacket = 2;
    format.mBytesPerFrame = 2;

    OSStatus status = AudioQueueNewOutput(&format,
                                          BBAudioQueueOutputCallback,
                                          (__bridge void *)self,
                                          NULL,
                                          NULL,
                                          0,
                                          &_audioQueue);
    if (status != noErr || !_audioQueue) {
        _audioQueue = NULL;
        return NO;
    }

    [self clearBuffer];
    _running = YES;

    UInt32 bufferBytes = kBBAudioFramesPerBuffer * sizeof(int16_t);
    for (int i = 0; i < kBBAudioBufferCount; ++i) {
        status = AudioQueueAllocateBuffer(_audioQueue, bufferBytes, &_buffers[i]);
        if (status != noErr || !_buffers[i]) {
            [self stop];
            return NO;
        }
        memset(_buffers[i]->mAudioData, 0, bufferBytes);
        _buffers[i]->mAudioDataByteSize = bufferBytes;
        AudioQueueEnqueueBuffer(_audioQueue, _buffers[i], 0, NULL);
    }

    status = AudioQueueStart(_audioQueue, NULL);
    if (status != noErr) {
        [self stop];
        return NO;
    }

    return YES;
}

- (void)stop {
    _running = NO;
    if (_audioQueue) {
        AudioQueueStop(_audioQueue, true);
        AudioQueueDispose(_audioQueue, true);
        _audioQueue = NULL;
    }
    memset(_buffers, 0, sizeof(_buffers));
    [self clearBuffer];
}

- (void)clearBuffer {
    if (_mutexInitialized) {
        pthread_mutex_lock(&_mutex);
    }
    _readIndex = 0;
    _writeIndex = 0;
    _queuedSamples = 0;
    memset(_ring, 0, sizeof(_ring));
    if (_mutexInitialized) {
        pthread_mutex_unlock(&_mutex);
    }
}

- (void)enqueueMonoSamples:(const int16_t *)samples count:(NSUInteger)sampleCount {
    if (!samples || sampleCount == 0 || !_running) {
        return;
    }

    if (_mutexInitialized) {
        pthread_mutex_lock(&_mutex);
    }

    for (NSUInteger i = 0; i < sampleCount; ++i) {
        if (_queuedSamples >= kBBAudioRingCapacity) {
            // Drop oldest sample to cap latency on frame spikes.
            _readIndex = (_readIndex + 1) % kBBAudioRingCapacity;
            _queuedSamples--;
        }
        _ring[_writeIndex] = _muted ? 0 : samples[i];
        _writeIndex = (_writeIndex + 1) % kBBAudioRingCapacity;
        _queuedSamples++;
    }

    if (_mutexInitialized) {
        pthread_mutex_unlock(&_mutex);
    }
}

- (void)fillAudioBuffer:(AudioQueueBufferRef)buffer {
    if (!buffer || !buffer->mAudioData) {
        return;
    }

    UInt32 capacitySamples = buffer->mAudioDataBytesCapacity / sizeof(int16_t);
    int16_t *dst = (int16_t *)buffer->mAudioData;

    if (_mutexInitialized) {
        pthread_mutex_lock(&_mutex);
    }

    UInt32 toCopy = (UInt32)_queuedSamples;
    if (toCopy > capacitySamples) {
        toCopy = capacitySamples;
    }

    for (UInt32 i = 0; i < toCopy; ++i) {
        dst[i] = _ring[_readIndex];
        _readIndex = (_readIndex + 1) % kBBAudioRingCapacity;
    }
    _queuedSamples -= toCopy;

    if (_mutexInitialized) {
        pthread_mutex_unlock(&_mutex);
    }

    if (toCopy < capacitySamples) {
        memset(dst + toCopy, 0, (capacitySamples - toCopy) * sizeof(int16_t));
    }
    buffer->mAudioDataByteSize = capacitySamples * sizeof(int16_t);
}

@end
