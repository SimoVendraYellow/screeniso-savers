#import <ScreenSaver/ScreenSaver.h>

#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface SIBadIgnoresWillstopView : ScreenSaverView {
    CALayer *_square;
    NSTimer *_timer;
}
@end

@implementation SIBadIgnoresWillstopView

// Animates with its own timer but never listens to com.apple.screensaver.willstop: on macOS 14 and later it keeps
// running after the screen saver ends.
- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self != nil) {
        self.wantsLayer = YES;
        self.layer.backgroundColor = [NSColor blackColor].CGColor;
        _square = [CALayer layer];
        _square.backgroundColor = [NSColor whiteColor].CGColor;
        _square.bounds = CGRectMake(0.0, 0.0, 200.0, 200.0);
        [self.layer addSublayer:_square];
    }
    return self;
}

- (void)startAnimation {
    [super startAnimation];
    if (_timer != nil) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30.0
                                             repeats:YES
                                               block:^(__unused NSTimer *timer) {
                                                   [weakSelf step];
                                               }];
}

- (void)step {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat phase = fmod(CACurrentMediaTime(), 4.0) / 4.0;
    _square.position = CGPointMake(100.0 + phase * (self.bounds.size.width - 200.0), self.bounds.size.height / 2.0);
    [CATransaction commit];
}

- (void)dealloc {
    [_timer invalidate];
}

@end
