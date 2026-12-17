#import "BBGameViewController.h"
#import "BBAudioQueueEngine.h"
#import "BBTouchControlsView.h"
#import "bb_static_core.h"

#import <QuartzCore/QuartzCore.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES1/gl.h>
#import <OpenGLES/ES1/glext.h>
#import <stdlib.h>
#import <string.h>

#ifndef BB_IOS_USE_GLES
#define BB_IOS_USE_GLES 1
#endif

static const NSUInteger kBBAudioDrainChunk = 2048;

#if BB_IOS_USE_GLES
@interface BBVideoSurfaceView : UIView
@end

@implementation BBVideoSurfaceView
+ (Class)layerClass {
    return [CAEAGLLayer class];
}
@end
#endif

@interface BBGameViewController () <BBTouchControlsDelegate> {
    BBStaticCore *_core;
    uint8_t *_frameRGBA;
    int16_t *_audioScratch;
    BOOL _romLoaded;
    BOOL _simulationPaused;

    CADisplayLink *_displayLink;

    BBAudioQueueEngine *_audioEngine;
    BBTouchControlsView *_touchControls;

    UIView *_romMissingOverlay;
    UILabel *_statusToastLabel;

#if BB_IOS_USE_GLES
    BBVideoSurfaceView *_videoView;
    EAGLContext *_glContext;
    GLuint _framebuffer;
    GLuint _colorRenderbuffer;
    GLuint _nesTexture;
    GLint _backingWidth;
    GLint _backingHeight;
#else
    UIView *_videoView;
    CALayer *_cgVideoLayer;
    CGColorSpaceRef _colorSpace;
#endif
}
@end

@implementation BBGameViewController

@synthesize simulationPaused = _simulationPaused;

- (void)dealloc {
    [self shutdownCore];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    _frameRGBA = (uint8_t *)calloc(BB_CORE_FRAME_PIXELS, 4u);
    _audioScratch = (int16_t *)calloc(kBBAudioDrainChunk, sizeof(int16_t));

    [self setupVideoSurface];
    [self setupTouchControls];
    [self setupStatusToast];

    _audioEngine = [[BBAudioQueueEngine alloc] init];
    [_audioEngine startWithSampleRate:(double)BB_CORE_AUDIO_SAMPLE_RATE];

    _core = bb_static_core_create();
    [self loadExpectedRom];
    [self startDisplayLink];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutVideoSurface];
    _touchControls.frame = self.view.bounds;
    if (_romMissingOverlay) {
        _romMissingOverlay.frame = self.view.bounds;
    }
    _statusToastLabel.frame = CGRectMake(16.0f, 40.0f, self.view.bounds.size.width - 32.0f, 24.0f);
}

#pragma mark - iOS 5 & iOS 6 Orientation Compatibility

- (BOOL)shouldAutorotate {
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)interfaceOrientation {
    (void)interfaceOrientation;
    return YES;
}

#pragma mark - Video Surface Setup & Rendering

- (void)setupVideoSurface {
#if BB_IOS_USE_GLES
    _videoView = [[BBVideoSurfaceView alloc] initWithFrame:self.view.bounds];
    _videoView.backgroundColor = [UIColor blackColor];
    CAEAGLLayer *eaglLayer = (CAEAGLLayer *)_videoView.layer;
    eaglLayer.opaque = YES;
    eaglLayer.drawableProperties = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithBool:NO], kEAGLDrawablePropertyRetainedBacking,
        kEAGLColorFormatRGBA8, kEAGLDrawablePropertyColorFormat,
        nil];
    if ([_videoView respondsToSelector:@selector(setContentScaleFactor:)]) {
        _videoView.contentScaleFactor = [[UIScreen mainScreen] scale];
    }
    [self.view addSubview:_videoView];

    _glContext = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES1];
    [EAGLContext setCurrentContext:_glContext];

    glGenFramebuffersOES(1, &_framebuffer);
    glGenRenderbuffersOES(1, &_colorRenderbuffer);
    glBindFramebufferOES(GL_FRAMEBUFFER_OES, _framebuffer);
    glBindRenderbufferOES(GL_RENDERBUFFER_OES, _colorRenderbuffer);
    glFramebufferRenderbufferOES(GL_FRAMEBUFFER_OES, GL_COLOR_ATTACHMENT0_OES,
                                 GL_RENDERBUFFER_OES, _colorRenderbuffer);

    // 256x256 power-of-two texture holds the 256x240 NES framebuffer cleanly on PowerVR SGX GPUs.
    glGenTextures(1, &_nesTexture);
    glBindTexture(GL_TEXTURE_2D, _nesTexture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    void *zeroTex = calloc(256u * 256u, 4u);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, zeroTex);
    free(zeroTex);

    glDisable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_DITHER);
    glDisable(GL_ALPHA_TEST);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrthof(-1.0f, 1.0f, -1.0f, 1.0f, -1.0f, 1.0f);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glEnable(GL_TEXTURE_2D);
    glEnableClientState(GL_VERTEX_ARRAY);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);

    [self rebuildRenderbufferStorage];
#else
    _videoView = [[UIView alloc] initWithFrame:self.view.bounds];
    _videoView.backgroundColor = [UIColor blackColor];
    [self.view addSubview:_videoView];

    _cgVideoLayer = [CALayer layer];
    _cgVideoLayer.magnificationFilter = kCAFilterNearest;
    _cgVideoLayer.minificationFilter = kCAFilterNearest;
    [_videoView.layer addSublayer:_cgVideoLayer];
    _colorSpace = CGColorSpaceCreateDeviceRGB();
#endif
}

- (void)layoutVideoSurface {
    CGSize bounds = self.view.bounds.size;
    BOOL isLandscape = bounds.width > bounds.height;
    CGFloat nesAspect = (CGFloat)BB_CORE_FRAME_WIDTH / (CGFloat)BB_CORE_FRAME_HEIGHT;

    CGRect targetFrame;
    if (isLandscape) {
        // Landscape: leave side gutters so the on-screen pad never covers the picture.
        targetFrame = [BBTouchControlsView landscapeVideoRectForSize:bounds aspect:nesAspect];
    } else {
        // Portrait: reserve space for top utility bar and dynamic bottom analog + SELECT/START deck
        CGFloat topPad = 40.0f;
        CGFloat minDim = fminf((float)bounds.width, (float)bounds.height);
        CGFloat marginBottom = roundf(fmaxf(14.0f, fminf(32.0f, (float)bounds.height * 0.055f)));
        CGFloat analogDiameter = roundf(fmaxf(92.0f, fminf(168.0f, minDim * 0.35f)));
        CGFloat metaH = roundf(fmaxf(20.0f, fminf(28.0f, minDim * 0.065f)));
        CGFloat reservedDeck = marginBottom + analogDiameter + metaH + 24.0f;

        CGFloat w = bounds.width;
        CGFloat h = floorf((float)(w / nesAspect));
        CGFloat maxH = fmaxf(120.0f, (float)(bounds.height - topPad - reservedDeck));
        if (h > maxH) {
            h = maxH;
            w = floorf((float)(h * nesAspect));
        }
        targetFrame = CGRectMake(floorf((float)((bounds.width - w) * 0.5f)),
                                 topPad,
                                 w, h);
    }

#if BB_IOS_USE_GLES
    _videoView.frame = targetFrame;
    [self rebuildRenderbufferStorage];
#else
    _videoView.frame = self.view.bounds;
    _cgVideoLayer.frame = targetFrame;
#endif
}

#if BB_IOS_USE_GLES
- (void)rebuildRenderbufferStorage {
    if (!_glContext) return;
    [EAGLContext setCurrentContext:_glContext];
    glBindFramebufferOES(GL_FRAMEBUFFER_OES, _framebuffer);
    glBindRenderbufferOES(GL_RENDERBUFFER_OES, _colorRenderbuffer);
    [_glContext renderbufferStorage:GL_RENDERBUFFER_OES fromDrawable:(CAEAGLLayer *)_videoView.layer];
    glGetRenderbufferParameterivOES(GL_RENDERBUFFER_OES, GL_RENDERBUFFER_WIDTH_OES, &_backingWidth);
    glGetRenderbufferParameterivOES(GL_RENDERBUFFER_OES, GL_RENDERBUFFER_HEIGHT_OES, &_backingHeight);
    glViewport(0, 0, _backingWidth, _backingHeight);
}
#endif

- (void)presentFramebuffer {
    if (!_frameRGBA) return;

#if BB_IOS_USE_GLES
    if (!_glContext) return;
    [EAGLContext setCurrentContext:_glContext];
    glBindTexture(GL_TEXTURE_2D, _nesTexture);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0,
                    (GLsizei)BB_CORE_FRAME_WIDTH,
                    (GLsizei)BB_CORE_FRAME_HEIGHT,
                    GL_RGBA, GL_UNSIGNED_BYTE, _frameRGBA);

    static const GLfloat vertices[] = {
        -1.0f, -1.0f,
         1.0f, -1.0f,
        -1.0f,  1.0f,
         1.0f,  1.0f
    };
    static const GLfloat maxV = (GLfloat)BB_CORE_FRAME_HEIGHT / 256.0f;
    static const GLfloat texCoords[] = {
        0.0f, maxV,
        1.0f, maxV,
        0.0f, 0.0f,
        1.0f, 0.0f
    };

    glVertexPointer(2, GL_FLOAT, 0, vertices);
    glTexCoordPointer(2, GL_FLOAT, 0, texCoords);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

    glBindRenderbufferOES(GL_RENDERBUFFER_OES, _colorRenderbuffer);
    [_glContext presentRenderbuffer:GL_RENDERBUFFER_OES];
#else
    if (!_colorSpace) return;
    size_t byteCount = (size_t)BB_CORE_FRAME_PIXELS * 4u;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, _frameRGBA, byteCount, NULL);
    CGImageRef img = CGImageCreate(BB_CORE_FRAME_WIDTH,
                                   BB_CORE_FRAME_HEIGHT,
                                   8,
                                   32,
                                   BB_CORE_FRAME_WIDTH * 4u,
                                   _colorSpace,
                                   kCGBitmapByteOrder32Big | kCGImageAlphaNoneSkipLast,
                                   provider,
                                   NULL,
                                   false,
                                   kCGRenderingIntentDefault);
    if (img) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _cgVideoLayer.contents = (__bridge id)img;
        [CATransaction commit];
        CGImageRelease(img);
    }
    if (provider) {
        CGDataProviderRelease(provider);
    }
#endif
}

#pragma mark - Touch Controls & HUD

- (void)setupTouchControls {
    _touchControls = [[BBTouchControlsView alloc] initWithFrame:self.view.bounds];
    _touchControls.delegate = self;
    _touchControls.videoAspect = (CGFloat)BB_CORE_FRAME_WIDTH / (CGFloat)BB_CORE_FRAME_HEIGHT;
    [self.view addSubview:_touchControls];
}

- (void)setupStatusToast {
    _statusToastLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _statusToastLabel.backgroundColor = [UIColor colorWithWhite:0.08f alpha:0.82f];
    _statusToastLabel.textColor = [UIColor whiteColor];
    _statusToastLabel.font = [UIFont boldSystemFontOfSize:12.0f];
    _statusToastLabel.textAlignment = NSTextAlignmentCenter;
    _statusToastLabel.layer.cornerRadius = 6.0f;
    _statusToastLabel.clipsToBounds = YES;
    _statusToastLabel.alpha = 0.0f;
    [self.view addSubview:_statusToastLabel];
}

- (void)showToastMessage:(NSString *)message {
    _statusToastLabel.text = message;
    _statusToastLabel.alpha = 1.0f;
    [UIView animateWithDuration:0.35 delay:1.5 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_statusToastLabel.alpha = 0.0f;
    } completion:nil];
}

#pragma mark - ROM Discovery & Static Core Lifecycle

- (NSString *)documentsDirectory {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return paths.count > 0 ? [paths objectAtIndex:0] : NSTemporaryDirectory();
}

- (NSArray *)candidateRomPaths {
    NSMutableArray *candidates = [NSMutableArray array];
    NSString *docs = [self documentsDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];

    [candidates addObject:[docs stringByAppendingPathComponent:@"bubble_bobble.nes"]];
    [candidates addObject:[docs stringByAppendingPathComponent:@"Bubble Bobble (USA).nes"]];

    NSArray *docFiles = [fm contentsOfDirectoryAtPath:docs error:nil];
    for (NSString *name in docFiles) {
        if ([[[name pathExtension] lowercaseString] isEqualToString:@"nes"]) {
            [candidates addObject:[docs stringByAppendingPathComponent:name]];
        }
    }

    NSString *bundled = [[NSBundle mainBundle] pathForResource:@"bubble_bobble" ofType:@"nes"];
    if (bundled) {
        [candidates addObject:bundled];
    }

    [candidates addObject:@"/var/mobile/Media/BubbleBobble/bubble_bobble.nes"];
    return candidates;
}

- (BOOL)loadExpectedRom {
    if (!_core) return NO;

    char errorBuf[256] = {0};
    for (NSString *path in [self candidateRomPaths]) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            continue;
        }
        if (bb_static_core_reset_file(_core, [path UTF8String], errorBuf, sizeof(errorBuf))) {
            _romLoaded = YES;
            [self hideRomMissingOverlay];
            if (bb_static_core_frame_copy_rgba(_core, _frameRGBA, BB_CORE_FRAME_WIDTH * 4u)) {
                [self presentFramebuffer];
            }
            [self showToastMessage:[NSString stringWithFormat:@"Loaded %@", [path lastPathComponent]]];
            return YES;
        }
    }

    _romLoaded = NO;
    [self showRomMissingOverlayWithReason:(errorBuf[0] ? [NSString stringWithUTF8String:errorBuf] : nil)];
    return NO;
}

- (void)showRomMissingOverlayWithReason:(NSString *)reason {
    if (!_romMissingOverlay) {
        _romMissingOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
        _romMissingOverlay.backgroundColor = [UIColor colorWithRed:0.06f green:0.08f blue:0.13f alpha:0.95f];

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 44, self.view.bounds.size.width - 40, 28)];
        title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        title.backgroundColor = [UIColor clearColor];
        title.textColor = [UIColor whiteColor];
        title.font = [UIFont boldSystemFontOfSize:17.0f];
        title.textAlignment = NSTextAlignmentCenter;
        title.text = @"Bubble Bobble (USA) ROM Required";
        [_romMissingOverlay addSubview:title];

        UILabel *body = [[UILabel alloc] initWithFrame:CGRectMake(24, 82, self.view.bounds.size.width - 48, 170)];
        body.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        body.backgroundColor = [UIColor clearColor];
        body.textColor = [UIColor colorWithWhite:0.82f alpha:1.0f];
        body.font = [UIFont systemFontOfSize:13.0f];
        body.numberOfLines = 0;
        body.textAlignment = NSTextAlignmentCenter;
        body.tag = 101;
        [_romMissingOverlay addSubview:body];

        UIButton *retry = [UIButton buttonWithType:UIButtonTypeRoundedRect];
        retry.frame = CGRectMake((self.view.bounds.size.width - 180) * 0.5f, 268, 180, 40);
        retry.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        [retry setTitle:@"Retry ROM Scan" forState:UIControlStateNormal];
        [retry addTarget:self action:@selector(loadExpectedRom) forControlEvents:UIControlEventTouchUpInside];
        [_romMissingOverlay addSubview:retry];

        [self.view addSubview:_romMissingOverlay];
    }

    UILabel *body = (UILabel *)[_romMissingOverlay viewWithTag:101];
    NSString *detail = reason.length > 0 ? [NSString stringWithFormat:@"\nLast validation error: %@", reason] : @"";
    body.text = [NSString stringWithFormat:
        @"Place your verified Bubble Bobble (USA) .nes ROM via iTunes File Sharing or SSH into:\n\n"
        @"Documents/bubble_bobble.nes\n"
        @"or /var/mobile/Media/BubbleBobble/bubble_bobble.nes%@",
        detail];
}

- (void)hideRomMissingOverlay {
    [_romMissingOverlay removeFromSuperview];
    _romMissingOverlay = nil;
}

#pragma mark - Game Loop (CADisplayLink synced to 60.0988 Hz)

- (void)startDisplayLink {
    if (_displayLink) return;
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onDisplayLink:)];
    _displayLink.frameInterval = 1;
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopDisplayLink {
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)onDisplayLink:(CADisplayLink *)link {
    (void)link;
    if (_simulationPaused || !_romLoaded || !_core) {
        return;
    }

    BBFrameResult result;
    memset(&result, 0, sizeof(result));
    uint8_t p1Mask = _touchControls.currentButtonsMask;

    if (!bb_static_core_advance_frame(_core, p1Mask, 0u, 0u, &result)) {
        _simulationPaused = YES;
        _touchControls.pausedState = YES;
        const char *trapName = bb_static_core_trap_name(result.trap);
        [self showToastMessage:[NSString stringWithFormat:@"Core stopped (%s)", trapName ? trapName : "trap"]];
        return;
    }

    [self drainCoreAudio];

    if (bb_static_core_frame_copy_rgba(_core, _frameRGBA, BB_CORE_FRAME_WIDTH * 4u)) {
        [self presentFramebuffer];
    }
}

- (void)drainCoreAudio {
    if (!_core || !_audioScratch) return;
    while (bb_static_core_audio_available(_core) > 0) {
        size_t readCount = bb_static_core_audio_read(_core, _audioScratch, kBBAudioDrainChunk);
        if (readCount == 0) break;
        [_audioEngine enqueueMonoSamples:_audioScratch count:(NSUInteger)readCount];
    }
}

#pragma mark - Pause, Mute & BBTouchControlsDelegate

- (void)setSimulationPaused:(BOOL)simulationPaused {
    _simulationPaused = simulationPaused;
    _touchControls.pausedState = simulationPaused;
    if (simulationPaused) {
        [_audioEngine clearBuffer];
    }
}

- (void)touchControlsDidTogglePause:(BBTouchControlsView *)controls {
    (void)controls;
    self.simulationPaused = !self.isSimulationPaused;
    [self showToastMessage:(self.isSimulationPaused ? @"Paused" : @"Resumed")];
}

- (void)touchControlsDidToggleMute:(BBTouchControlsView *)controls {
    _audioEngine.muted = !_audioEngine.isMuted;
    controls.mutedState = _audioEngine.isMuted;
    [self showToastMessage:(_audioEngine.isMuted ? @"Audio Muted" : @"Audio Enabled")];
}

- (void)shutdownCore {
    [self stopDisplayLink];
    if (_audioEngine) {
        [_audioEngine stop];
        _audioEngine = nil;
    }
    if (_core) {
        bb_static_core_destroy(_core);
        _core = NULL;
    }
#if BB_IOS_USE_GLES
    if (_glContext) {
        [EAGLContext setCurrentContext:_glContext];
        if (_nesTexture) {
            glDeleteTextures(1, &_nesTexture);
            _nesTexture = 0;
        }
        if (_framebuffer) {
            glDeleteFramebuffersOES(1, &_framebuffer);
            _framebuffer = 0;
        }
        if (_colorRenderbuffer) {
            glDeleteRenderbuffersOES(1, &_colorRenderbuffer);
            _colorRenderbuffer = 0;
        }
        [EAGLContext setCurrentContext:nil];
        _glContext = nil;
    }
#else
    if (_colorSpace) {
        CGColorSpaceRelease(_colorSpace);
        _colorSpace = NULL;
    }
#endif
    free(_frameRGBA);
    _frameRGBA = NULL;
    free(_audioScratch);
    _audioScratch = NULL;
}

@end
