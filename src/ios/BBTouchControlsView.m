#import "BBTouchControlsView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface BBTouchControlsView () {
    NSMutableArray *_buttonTouches;
    NSMutableArray *_buttonMasks;

    UITouch *_analogTouch;
    CGRect _analogBaseRect;
    CGPoint _analogKnobOffset;
    CGPoint _analogVector;
    uint8_t _analogDirectionMask;

    CGRect _buttonARect;
    CGRect _buttonBRect;
    CGRect _startRect;
    CGRect _selectRect;

    /* Hardware-composited layers (avoids full-screen Retina drawRect: CPU backing stores) */
    CALayer *_analogBaseLayer;
    CALayer *_analogHLineLayer;
    CALayer *_analogVLineLayer;
    CALayer *_analogKnobLayer;

    CALayer *_buttonALayer;
    CATextLayer *_buttonALabel;
    CALayer *_buttonBLayer;
    CATextLayer *_buttonBLabel;
    CALayer *_selectLayer;
    CATextLayer *_selectLabel;
    CALayer *_startLayer;
    CATextLayer *_startLabel;

    UIButton *_pauseButton;
    UIButton *_muteButton;
    uint8_t _currentButtonsMask;
}
@end

@implementation BBTouchControlsView

@synthesize delegate = _delegate;
@synthesize currentButtonsMask = _currentButtonsMask;
@synthesize analogVector = _analogVector;
@synthesize pausedState = _pausedState;
@synthesize mutedState = _mutedState;
@synthesize videoAspect = _videoAspect;

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.multipleTouchEnabled = YES;
        self.exclusiveTouch = NO;
        _videoAspect = 256.0f / 240.0f;
        _buttonTouches = [[NSMutableArray alloc] init];
        _buttonMasks = [[NSMutableArray alloc] init];
        _analogTouch = nil;
        _analogKnobOffset = CGPointZero;
        _analogVector = CGPointZero;
        _analogDirectionMask = 0;

        [self buildControlLayers];
        [self buildUtilityButtons];
    }
    return self;
}

- (CATextLayer *)makeCenteredTextLayer:(NSString *)text fontSize:(CGFloat)fontSize {
    CATextLayer *tl = [CATextLayer layer];
    tl.string = text;
    tl.fontSize = fontSize;
    tl.font = (__bridge CFTypeRef)@"Helvetica-Bold";
    tl.alignmentMode = kCAAlignmentCenter;
    tl.foregroundColor = [UIColor colorWithWhite:1.0f alpha:0.96f].CGColor;
    tl.contentsScale = [[UIScreen mainScreen] scale];
    return tl;
}

- (CALayer *)makeButtonLayerWithLabel:(CATextLayer *)label {
    CALayer *layer = [CALayer layer];
    [layer addSublayer:label];
    [self.layer addSublayer:layer];
    return layer;
}

- (void)buildControlLayers {
    /* Analog stick: dark disc with thin crosshair and a light grey knob. */
    _analogBaseLayer = [CALayer layer];
    _analogBaseLayer.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.45f].CGColor;
    _analogBaseLayer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.22f].CGColor;
    _analogBaseLayer.borderWidth = 1.5f;
    [self.layer addSublayer:_analogBaseLayer];

    _analogHLineLayer = [CALayer layer];
    _analogHLineLayer.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.16f].CGColor;
    [_analogBaseLayer addSublayer:_analogHLineLayer];

    _analogVLineLayer = [CALayer layer];
    _analogVLineLayer.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.16f].CGColor;
    [_analogBaseLayer addSublayer:_analogVLineLayer];

    _analogKnobLayer = [CALayer layer];
    _analogKnobLayer.borderWidth = 2.0f;
    [self.layer addSublayer:_analogKnobLayer];

    _buttonBLabel = [self makeCenteredTextLayer:@"B" fontSize:20.0f];
    _buttonBLayer = [self makeButtonLayerWithLabel:_buttonBLabel];
    _buttonALabel = [self makeCenteredTextLayer:@"A" fontSize:20.0f];
    _buttonALayer = [self makeButtonLayerWithLabel:_buttonALabel];
    _selectLabel  = [self makeCenteredTextLayer:@"SELECT" fontSize:12.0f];
    _selectLayer  = [self makeButtonLayerWithLabel:_selectLabel];
    _startLabel   = [self makeCenteredTextLayer:@"START" fontSize:12.0f];
    _startLayer   = [self makeButtonLayerWithLabel:_startLabel];
}

- (UIButton *)makeUtilityButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor colorWithWhite:0.95f alpha:0.9f] forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateHighlighted];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0f];
    btn.backgroundColor = [UIColor colorWithWhite:0.17f alpha:1.0f];
    btn.layer.cornerRadius = 7.0f;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:btn];
    return btn;
}

- (void)buildUtilityButtons {
    _pauseButton = [self makeUtilityButtonWithTitle:@"PAUSE" action:@selector(onPauseTapped)];
    _muteButton  = [self makeUtilityButtonWithTitle:@"SOUND" action:@selector(onMuteTapped)];
}

- (void)setPausedState:(BOOL)pausedState {
    _pausedState = pausedState;
    [_pauseButton setTitle:(pausedState ? @"RESUME" : @"PAUSE") forState:UIControlStateNormal];
}

- (void)setMutedState:(BOOL)mutedState {
    _mutedState = mutedState;
    [_muteButton setTitle:(mutedState ? @"MUTED" : @"SOUND") forState:UIControlStateNormal];
}

- (void)onPauseTapped {
    if ([self.delegate respondsToSelector:@selector(touchControlsDidTogglePause:)]) {
        [self.delegate touchControlsDidTogglePause:self];
    }
}

- (void)onMuteTapped {
    if ([self.delegate respondsToSelector:@selector(touchControlsDidToggleMute:)]) {
        [self.delegate touchControlsDidToggleMute:self];
    }
}

+ (CGFloat)sideMarginForWidth:(CGFloat)w {
    return roundf(fmaxf(12.0f, fminf(28.0f, (float)w * 0.035f)));
}

static const CGFloat kBBLandscapeBarHeight = 34.0f;

/* Landscape: a top bar holds PAUSE/SOUND, the picture fills the rest of the height and is centered,
   and the pad lives in the empty gutters left and right of the picture. */
+ (CGRect)landscapeVideoRectForSize:(CGSize)size aspect:(CGFloat)aspect {
    CGFloat h = size.height - kBBLandscapeBarHeight;
    CGFloat w = floorf((float)(h * aspect));
    if (w > size.width) {
        w = size.width;
        h = floorf((float)(w / aspect));
    }
    return CGRectMake(floorf((float)((size.width - w) * 0.5f)), kBBLandscapeBarHeight, w, h);
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGSize size = self.bounds.size;
    CGFloat w = size.width;
    CGFloat h = size.height;
    if (w <= 0.0f || h <= 0.0f) return;

    BOOL isLandscape = w > h;
    CGFloat minDim = fminf((float)w, (float)h);

    CGFloat marginX = [BBTouchControlsView sideMarginForWidth:w];
    CGFloat marginBottom = roundf(fmaxf(14.0f, fminf(32.0f, (float)h * 0.055f)));

    CGFloat utilH = 26.0f;
    CGFloat utilGap = 6.0f;
    CGFloat topY = 8.0f;

    if (isLandscape) {
        CGRect videoRect = [BBTouchControlsView landscapeVideoRectForSize:size aspect:_videoAspect];
        CGFloat gutter = CGRectGetMinX(videoRect);
        CGFloat edge = 8.0f;
        CGFloat bottom = 16.0f;
        CGFloat gutterAvail = fmaxf(60.0f, (float)(gutter - edge - 3.0f));

        /* Stick fills the left gutter, bottom-left. */
        CGFloat analogDiameter = roundf(fmaxf(84.0f, fminf(168.0f, (float)gutterAvail)));
        _analogBaseRect = CGRectMake(edge, h - bottom - analogDiameter, analogDiameter, analogDiameter);

        /* A upper-right, B lower-left: cluster is ~2.2 buttons wide with a clear gap between the circles. */
        CGFloat btnDiameter = roundf(fmaxf(40.0f, fminf(78.0f, (float)(gutterAvail / 2.2f))));
        CGFloat rightEdge = w - edge;
        _buttonBRect = CGRectMake(rightEdge - btnDiameter - roundf(btnDiameter * 1.19f),
                                  h - bottom - btnDiameter,
                                  btnDiameter, btnDiameter);
        _buttonARect = CGRectMake(rightEdge - btnDiameter,
                                  CGRectGetMinY(_buttonBRect) - roundf(btnDiameter * 0.60f),
                                  btnDiameter, btnDiameter);

        /* SELECT / START: rounded rectangles in the gutters, level with each other, above the stick. */
        CGFloat metaW = roundf(fminf(96.0f, (float)gutterAvail));
        CGFloat metaH = 34.0f;
        CGFloat metaY = roundf(CGRectGetMinY(_analogBaseRect) - metaH - 13.0f);
        _selectRect = CGRectMake(edge, metaY, metaW, metaH);
        _startRect  = CGRectMake(rightEdge - metaW, metaY, metaW, metaH);

        /* Utility buttons sit in the top bar, left-aligned. */
        CGFloat barUtilW = 64.0f;
        _pauseButton.frame = CGRectMake(edge, 4.0f, barUtilW, utilH);
        _muteButton.frame  = CGRectMake(edge + barUtilW + utilGap, 4.0f, barUtilW, utilH);

        [self syncControlLayers];
        return;
    }

    CGFloat analogDiameter = roundf(fmaxf(92.0f, fminf(168.0f, minDim * 0.35f)));
    CGFloat btnDiameter = roundf(fmaxf(48.0f, fminf(78.0f, minDim * 0.165f)));
    CGFloat btnGap = roundf(fmaxf(8.0f, fminf(18.0f, btnDiameter * 0.22f)));

    _analogBaseRect = CGRectMake(marginX, h - marginBottom - analogDiameter, analogDiameter, analogDiameter);

    CGFloat rightEdge = w - marginX;
    CGFloat stagger = roundf(btnDiameter * 0.22f);
    _buttonARect = CGRectMake(rightEdge - btnDiameter,
                              h - marginBottom - btnDiameter - stagger,
                              btnDiameter,
                              btnDiameter);
    _buttonBRect = CGRectMake(CGRectGetMinX(_buttonARect) - btnGap - btnDiameter,
                              h - marginBottom - btnDiameter + 2.0f,
                              btnDiameter,
                              btnDiameter);

    CGFloat metaW = roundf(fmaxf(50.0f, fminf(74.0f, minDim * 0.16f)));
    CGFloat metaH = roundf(fmaxf(20.0f, fminf(28.0f, minDim * 0.065f)));
    CGFloat metaGap = 10.0f;
    CGFloat neededMetaW = metaW * 2.0f + metaGap;

    CGFloat clearLeft = CGRectGetMaxX(_analogBaseRect) + 12.0f;
    CGFloat clearRight = CGRectGetMinX(_buttonBRect) - 12.0f;
    CGFloat centerX = w * 0.5f;
    CGFloat metaY;

    if ((clearRight - clearLeft) >= neededMetaW) {
        centerX = (clearLeft + clearRight) * 0.5f;
        metaY = h - metaH - roundf(marginBottom * 0.60f);
    } else {
        CGFloat highestThumbTop = fminf((float)CGRectGetMinY(_analogBaseRect), (float)CGRectGetMinY(_buttonARect));
        metaY = highestThumbTop - metaH - 12.0f;
    }

    _selectRect = CGRectMake(roundf(centerX - metaW - (metaGap * 0.5f)), roundf(metaY), metaW, metaH);
    _startRect  = CGRectMake(roundf(centerX + (metaGap * 0.5f)),         roundf(metaY), metaW, metaH);

    CGFloat utilW = roundf(fmaxf(52.0f, fminf(64.0f, (w - 32.0f) / 4.3f)));
    CGFloat totalUtilW = utilW * 2.0f + utilGap;
    CGFloat utilStartX = (w - totalUtilW) * 0.5f;

    _pauseButton.frame = CGRectMake(utilStartX, topY, utilW, utilH);
    _muteButton.frame  = CGRectMake(utilStartX + utilW + utilGap, topY, utilW, utilH);

    [self syncControlLayers];
}

- (void)setLabel:(CATextLayer *)label size:(CGFloat)fontSize inRect:(CGRect)rect {
    label.fontSize = fontSize;
    CGFloat lh = ceilf((float)(fontSize * 1.25f));
    label.frame = CGRectMake(0.0f, roundf((rect.size.height - lh) * 0.5f), rect.size.width, lh);
}

- (void)syncControlLayers {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CGFloat diameter = _analogBaseRect.size.width;
    CGFloat baseRadius = diameter * 0.5f;
    _analogBaseLayer.frame = _analogBaseRect;
    _analogBaseLayer.cornerRadius = baseRadius;

    CGFloat lineInset = roundf(diameter * 0.12f);
    _analogHLineLayer.frame = CGRectMake(lineInset, roundf(baseRadius - 0.5f), diameter - lineInset * 2.0f, 1.0f);
    _analogVLineLayer.frame = CGRectMake(roundf(baseRadius - 0.5f), lineInset, 1.0f, diameter - lineInset * 2.0f);

    CGFloat knobDiameter = roundf(diameter * 0.45f);
    CGPoint knobCenter = CGPointMake(CGRectGetMidX(_analogBaseRect) + _analogKnobOffset.x,
                                     CGRectGetMidY(_analogBaseRect) + _analogKnobOffset.y);
    _analogKnobLayer.bounds = CGRectMake(0.0f, 0.0f, knobDiameter, knobDiameter);
    _analogKnobLayer.position = knobCenter;
    _analogKnobLayer.cornerRadius = knobDiameter * 0.5f;

    BOOL engaged = (_analogTouch != nil);
    _analogKnobLayer.backgroundColor = [UIColor colorWithWhite:(engaged ? 0.62f : 0.50f) alpha:0.85f].CGColor;
    _analogKnobLayer.borderColor = [UIColor colorWithWhite:(engaged ? 0.85f : 0.72f) alpha:0.9f].CGColor;

    UIColor *redIdle   = [UIColor colorWithRed:0.64f green:0.13f blue:0.16f alpha:0.95f];
    UIColor *redActive = [UIColor colorWithRed:0.88f green:0.20f blue:0.22f alpha:0.98f];
    UIColor *redBorder = [UIColor colorWithWhite:1.0f alpha:0.18f];

    CGFloat btnFont = roundf(_buttonARect.size.width * 0.42f);
    _buttonBLayer.frame = _buttonBRect;
    _buttonBLayer.cornerRadius = _buttonBRect.size.width * 0.5f;
    _buttonBLayer.borderWidth = 1.0f;
    _buttonBLayer.borderColor = redBorder.CGColor;
    _buttonBLayer.backgroundColor = (((_currentButtonsMask & BBNESButtonB) != 0) ? redActive : redIdle).CGColor;
    [self setLabel:_buttonBLabel size:btnFont inRect:_buttonBRect];

    _buttonALayer.frame = _buttonARect;
    _buttonALayer.cornerRadius = _buttonARect.size.width * 0.5f;
    _buttonALayer.borderWidth = 1.0f;
    _buttonALayer.borderColor = redBorder.CGColor;
    _buttonALayer.backgroundColor = (((_currentButtonsMask & BBNESButtonA) != 0) ? redActive : redIdle).CGColor;
    [self setLabel:_buttonALabel size:btnFont inRect:_buttonARect];

    UIColor *metaIdle   = [UIColor colorWithWhite:0.20f alpha:0.92f];
    UIColor *metaActive = [UIColor colorWithWhite:0.42f alpha:0.95f];
    UIColor *metaBorder = [UIColor colorWithWhite:0.55f alpha:0.85f];

    CGFloat metaFont = roundf(_selectRect.size.height * 0.44f);
    CGFloat metaRadius = fminf(8.0f, (float)(_selectRect.size.height * 0.30f));
    _selectLayer.frame = _selectRect;
    _selectLayer.cornerRadius = metaRadius;
    _selectLayer.borderWidth = 2.0f;
    _selectLayer.borderColor = metaBorder.CGColor;
    _selectLayer.backgroundColor = (((_currentButtonsMask & BBNESButtonSelect) != 0) ? metaActive : metaIdle).CGColor;
    [self setLabel:_selectLabel size:metaFont inRect:_selectRect];

    _startLayer.frame = _startRect;
    _startLayer.cornerRadius = metaRadius;
    _startLayer.borderWidth = 2.0f;
    _startLayer.borderColor = metaBorder.CGColor;
    _startLayer.backgroundColor = (((_currentButtonsMask & BBNESButtonStart) != 0) ? metaActive : metaIdle).CGColor;
    [self setLabel:_startLabel size:metaFont inRect:_startRect];

    [CATransaction commit];
}

- (void)updateAnalogForPoint:(CGPoint)point {
    CGPoint center = CGPointMake(CGRectGetMidX(_analogBaseRect), CGRectGetMidY(_analogBaseRect));
    CGFloat baseRadius = _analogBaseRect.size.width * 0.5f;
    CGFloat maxTravel = baseRadius * 0.55f;
    if (maxTravel <= 1.0f) return;

    CGFloat dx = point.x - center.x;
    CGFloat dy = point.y - center.y;
    CGFloat dist = hypot(dx, dy);

    if (dist > maxTravel) {
        CGFloat scale = maxTravel / dist;
        dx *= scale;
        dy *= scale;
        dist = maxTravel;
    }

    _analogKnobOffset = CGPointMake(dx, dy);
    _analogVector = CGPointMake(dx / maxTravel, dy / maxTravel);

    uint8_t dirMask = 0;
    CGFloat normalizedMag = dist / maxTravel;
    if (normalizedMag >= 0.22f) {
        CGFloat nx = dx / dist;
        CGFloat ny = dy / dist;
        const CGFloat sectorThreshold = 0.3827f;
        if (nx <= -sectorThreshold) dirMask |= BBNESButtonLeft;
        else if (nx >= sectorThreshold) dirMask |= BBNESButtonRight;
        if (ny <= -sectorThreshold) dirMask |= BBNESButtonUp;
        else if (ny >= sectorThreshold) dirMask |= BBNESButtonDown;
    }
    _analogDirectionMask = dirMask;
}

- (void)resetAnalog {
    _analogTouch = nil;
    _analogKnobOffset = CGPointZero;
    _analogVector = CGPointZero;
    _analogDirectionMask = 0;
}

- (uint8_t)actionMaskForPoint:(CGPoint)point {
    uint8_t mask = 0;
    CGFloat slop = (self.bounds.size.width > self.bounds.size.height) ? 6.0f : 12.0f;

    CGPoint centerA = CGPointMake(CGRectGetMidX(_buttonARect), CGRectGetMidY(_buttonARect));
    CGFloat radiusA = (_buttonARect.size.width * 0.5f) + slop;
    if (hypot(point.x - centerA.x, point.y - centerA.y) <= radiusA) {
        mask |= BBNESButtonA;
    }

    CGPoint centerB = CGPointMake(CGRectGetMidX(_buttonBRect), CGRectGetMidY(_buttonBRect));
    CGFloat radiusB = (_buttonBRect.size.width * 0.5f) + slop;
    if (hypot(point.x - centerB.x, point.y - centerB.y) <= radiusB) {
        mask |= BBNESButtonB;
    }

    if (CGRectContainsPoint(CGRectInset(_selectRect, -8.0f, -10.0f), point)) {
        mask |= BBNESButtonSelect;
    }
    if (CGRectContainsPoint(CGRectInset(_startRect, -8.0f, -10.0f), point)) {
        mask |= BBNESButtonStart;
    }

    return mask;
}

- (void)recomputeMask {
    uint8_t combined = _analogDirectionMask;
    for (NSNumber *num in _buttonMasks) {
        combined |= (uint8_t)[num unsignedIntValue];
    }

    if ((combined & (BBNESButtonLeft | BBNESButtonRight)) == (BBNESButtonLeft | BBNESButtonRight)) {
        combined &= (uint8_t)~(BBNESButtonLeft | BBNESButtonRight);
    }
    if ((combined & (BBNESButtonUp | BBNESButtonDown)) == (BBNESButtonUp | BBNESButtonDown)) {
        combined &= (uint8_t)~(BBNESButtonUp | BBNESButtonDown);
    }

    _currentButtonsMask = combined;
    [self syncControlLayers];
}

- (BOOL)pointInsideAnalogCaptureZone:(CGPoint)point {
    CGPoint center = CGPointMake(CGRectGetMidX(_analogBaseRect), CGRectGetMidY(_analogBaseRect));
    CGFloat captureRadius = (_analogBaseRect.size.width * 0.5f) + 22.0f;
    return hypot(point.x - center.x, point.y - center.y) <= captureRadius;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    (void)event;
    for (UITouch *touch in touches) {
        CGPoint pt = [touch locationInView:self];
        if (!_analogTouch && [self pointInsideAnalogCaptureZone:pt]) {
            _analogTouch = touch;
            [self updateAnalogForPoint:pt];
        } else {
            uint8_t mask = [self actionMaskForPoint:pt];
            [_buttonTouches addObject:touch];
            [_buttonMasks addObject:[NSNumber numberWithUnsignedInt:mask]];
        }
    }
    [self recomputeMask];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    (void)event;
    for (UITouch *touch in touches) {
        CGPoint pt = [touch locationInView:self];
        if (touch == _analogTouch) {
            [self updateAnalogForPoint:pt];
        } else {
            NSUInteger idx = [_buttonTouches indexOfObjectIdenticalTo:touch];
            if (idx != NSNotFound) {
                uint8_t mask = [self actionMaskForPoint:pt];
                [_buttonMasks replaceObjectAtIndex:idx
                                       withObject:[NSNumber numberWithUnsignedInt:mask]];
            }
        }
    }
    [self recomputeMask];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    (void)event;
    for (UITouch *touch in touches) {
        if (touch == _analogTouch) {
            [self resetAnalog];
        } else {
            NSUInteger idx = [_buttonTouches indexOfObjectIdenticalTo:touch];
            if (idx != NSNotFound) {
                [_buttonTouches removeObjectAtIndex:idx];
                [_buttonMasks removeObjectAtIndex:idx];
            }
        }
    }
    [self recomputeMask];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    (void)event;
    [self touchesEnded:touches withEvent:event];
}

@end
