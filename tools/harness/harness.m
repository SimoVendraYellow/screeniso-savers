// Offscreen checks for any community saver. Knows nothing of the saver's internals: it starts and stops the view
// like legacyScreenSaver does, runs it in real time and looks at the pixels. Never installs the saver and never
// starts ScreenSaverEngine. The one system-wide effect is the com.apple.screensaver.willstop notification, the same
// one macOS posts at every stop: with no screen saver running nobody acts on it.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <ScreenSaver/ScreenSaver.h>

#import "Support.h"

static NSString *const kWillStopNotification = @"com.apple.screensaver.willstop";
static const NSSize kFullSize = {1512.0, 982.0};
static const NSSize kPreviewSize = {296.0, 184.0};
static const NSSize kPortraitSize = {640.0, 1136.0};
// Share of one core the harness may use while nothing animates.
static const double kIdleCPUPercent = 3.0;

#pragma mark - Hosting

static ScreenSaverView *MakeView(Class cls, NSSize size, BOOL isPreview) {
    return [(ScreenSaverView *)[cls alloc] initWithFrame:NSMakeRect(0.0, 0.0, size.width, size.height)
                                               isPreview:isPreview];
}

// An offscreen window, never ordered front: it gives the view a backing scale and a window, as in the host.
static NSWindow *HostWindow(NSView *view) {
    NSRect frame = NSMakeRect(0.0, 0.0, MAX(view.frame.size.width, 1.0), MAX(view.frame.size.height, 1.0));
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.releasedWhenClosed = NO;
    window.contentView = view;
    return window;
}

static void Run(NSTimeInterval seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static double CPUPercentWhileRunning(NSTimeInterval seconds) {
    double cpuBefore = ProcessCPUSeconds();
    CFTimeInterval wallBefore = CACurrentMediaTime();
    Run(seconds);
    return (ProcessCPUSeconds() - cpuBefore) / (CACurrentMediaTime() - wallBefore) * 100.0;
}

// A saver that cannot finish its work on the main thread would hang the run loop forever.
static void StartWatchdog(double seconds) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                       fprintf(stderr, "FAIL harness timed out after %.0f s: the saver blocks the main thread\n",
                               seconds);
                       _exit(3);
                   });
}

#pragma mark - Pixels

static double LuminanceDeviation(Frame *frame) {
    double sum = 0.0, squares = 0.0;
    size_t count = 0;
    for (size_t y = 0; y < frame.height; y += 4) {
        for (size_t x = 0; x < frame.width; x += 4) {
            double value = Luminance([frame pixelAtX:x y:y]);
            sum += value;
            squares += value * value;
            count += 1;
        }
    }
    double mean = sum / (double)count;
    return sqrt(MAX(squares / (double)count - mean * mean, 0.0));
}

static double ChangedShare(Frame *first, Frame *second) {
    size_t changed = 0, count = 0;
    for (size_t y = 0; y < first.height; y += 3) {
        for (size_t x = 0; x < first.width; x += 3) {
            const uint8_t *a = [first pixelAtX:x y:y];
            const uint8_t *b = [second pixelAtX:x y:y];
            if (abs(a[0] - b[0]) > 2 || abs(a[1] - b[1]) > 2 || abs(a[2] - b[2]) > 2) {
                changed += 1;
            }
            count += 1;
        }
    }
    return (double)changed / (double)count;
}

static void CheckDrawn(Frame *frame, NSString *name) {
    double deviation = LuminanceDeviation(frame);
    Check(deviation > 2.0,
          [NSString stringWithFormat:@"%@: draws something, not a uniform colour (deviation %.1f)", name, deviation]);
}

static void CheckMoves(Frame *first, Frame *second, NSString *name) {
    double share = ChangedShare(first, second) * 100.0;
    Check(share > 0.1, [NSString stringWithFormat:@"%@: the picture changes over time (%.2f%% of pixels)", name, share]);
}

// A clock may change a few pixels once a minute, so only two changes in a row count as still animating.
static void CheckStopped(NSView *view, NSString *event) {
    Run(0.5);
    Frame *first = Render(view, 1.0);
    double cpu = CPUPercentWhileRunning(1.0);
    Frame *second = Render(view, 1.0);
    Run(0.5);
    Frame *third = Render(view, 1.0);
    BOOL stillMoving = ChangedShare(first, second) > 0.001 && ChangedShare(second, third) > 0.001;
    Check(!stillMoving, [NSString stringWithFormat:@"after %@ the picture stops changing", event]);
    Check(cpu < kIdleCPUPercent,
          [NSString stringWithFormat:@"after %@ nothing runs (%.2f%% of a core)", event, cpu]);
}

static void WritePNG(Frame *frame, NSString *directory, NSString *file) {
    Check([frame writePNG:[directory stringByAppendingPathComponent:file]],
          [NSString stringWithFormat:@"%@ written", file]);
}

#pragma mark - Modes

static int RunChecks(Class principal, NSString *outputDir) {
    StartWatchdog(120.0);
    __weak ScreenSaverView *weakFull = nil;
    __weak ScreenSaverView *weakPreview = nil;
    __weak ScreenSaverView *weakPortrait = nil;
    __weak ScreenSaverView *weakZero = nil;
    @autoreleasepool {
        ScreenSaverView *full = MakeView(principal, kFullSize, NO);
        NSWindow *fullWindow = HostWindow(full);
        weakFull = full;
        [full startAnimation];
        Run(1.5);
        Frame *first = Render(full, 1.0);
        Run(1.0);
        Frame *second = Render(full, 1.0);
        WritePNG(first, outputDir, @"full-1.png");
        WritePNG(second, outputDir, @"full-2.png");
        CheckDrawn(first, @"full screen 1512x982");
        CheckMoves(first, second, @"full screen");

        ScreenSaverView *preview = MakeView(principal, kPreviewSize, YES);
        NSWindow *previewWindow = HostWindow(preview);
        weakPreview = preview;
        [preview startAnimation];
        Run(1.0);
        Frame *previewFrame = Render(preview, 2.0);
        WritePNG(previewFrame, outputDir, @"preview.png");
        CheckDrawn(previewFrame, @"System Settings preview 296x184");
        [preview stopAnimation];

        ScreenSaverView *portrait = MakeView(principal, kPortraitSize, NO);
        NSWindow *portraitWindow = HostWindow(portrait);
        weakPortrait = portrait;
        [portrait startAnimation];
        Run(0.5);
        Frame *portraitFrame = Render(portrait, 1.0);
        WritePNG(portraitFrame, outputDir, @"portrait.png");
        CheckDrawn(portraitFrame, @"portrait screen 640x1136");
        [portrait stopAnimation];

        ScreenSaverView *zero = MakeView(principal, NSZeroSize, YES);
        weakZero = zero;
        [zero startAnimation];
        Run(0.2);
        [zero stopAnimation];
        Check(YES, @"zero-size instance starts and stops without crashing");

        // macOS 14 and later often skip stopAnimation: the notification is what a saver must act on.
        [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kWillStopNotification
                                                                       object:nil
                                                                     userInfo:nil
                                                           deliverImmediately:YES];
        CheckStopped(full, kWillStopNotification);

        [full startAnimation];
        Run(1.0);
        Frame *restarted = Render(full, 1.0);
        Run(0.6);
        CheckDrawn(restarted, @"after a restart");
        CheckMoves(restarted, Render(full, 1.0), @"after a restart");

        [full stopAnimation];
        CheckStopped(full, @"stopAnimation");

        for (NSWindow *window in @[ fullWindow, previewWindow, portraitWindow ]) {
            window.contentView = nil;
            [window close];
        }
    }
    Run(0.3);
    Check(weakFull == nil && weakPreview == nil && weakPortrait == nil && weakZero == nil,
          @"every instance is deallocated once released (no retain cycle through timers or observers)");

    fprintf(gReport, "%s\n", gFailures == 0 ? "all checks passed" : "checks failed");
    return gFailures == 0 ? 0 : 1;
}

// Streams raw RGBA frames of kFullSize on stdout, in real time. When rendering falls behind, the last frame is
// repeated so the video keeps the speed of the saver.
static int RunVideo(Class principal, double seconds, double fps) {
    StartWatchdog(seconds * 4.0 + 60.0);
    ScreenSaverView *view = MakeView(principal, kFullSize, NO);
    NSWindow *window = HostWindow(view);
    [view startAnimation];
    Run(0.5);
    int frames = (int)lround(seconds * fps);
    int rendered = 0;
    Frame *last = nil;
    CFTimeInterval start = CACurrentMediaTime();
    for (int i = 0; i < frames; i++) {
        @autoreleasepool {
            CFTimeInterval slot = start + (double)i / fps;
            CFTimeInterval now = CACurrentMediaTime();
            if (now < slot) {
                Run(slot - now);
            }
            if (last == nil || CACurrentMediaTime() < slot + 1.0 / fps) {
                last = Render(view, 1.0);
                rendered += 1;
            }
            fwrite(last.pixels.bytes, 1, last.pixels.length, stdout);
        }
    }
    fflush(stdout);
    [view stopAnimation];
    window.contentView = nil;
    [window close];
    fprintf(stderr, "video: %d frames, %d rendered, %d repeated\n", frames, rendered, frames - rendered);
    return 0;
}

// Measures CPU with the saver on screen, like the host shows it. Fails when the average exceeds maxPercent.
static int RunSoak(Class principal, double seconds, double maxPercent) {
    StartWatchdog(seconds + 60.0);
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    NSRect screen = [NSScreen mainScreen].frame;
    NSRect frame = NSMakeRect(NSMinX(screen), NSMinY(screen), MIN(kFullSize.width, NSWidth(screen)),
                              MIN(kFullSize.height, NSHeight(screen)));
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.releasedWhenClosed = NO;
    ScreenSaverView *view = MakeView(principal, frame.size, NO);
    window.contentView = view;
    [window orderFrontRegardless];
    [view startAnimation];
    Run(1.0);

    double peak = 0.0;
    int samples = 0;
    double startCPU = ProcessCPUSeconds();
    CFTimeInterval startWall = CACurrentMediaTime();
    while (CACurrentMediaTime() - startWall < seconds) {
        double share = CPUPercentWhileRunning(1.0);
        samples += 1;
        peak = MAX(peak, share);
        fprintf(gReport, "sample %2d cpu=%.2f%%\n", samples, share);
    }
    double overall = (ProcessCPUSeconds() - startCPU) / (CACurrentMediaTime() - startWall) * 100.0;
    [view stopAnimation];
    [window orderOut:nil];
    window.contentView = nil;
    [window close];

    fprintf(gReport, "window %.0fx%.0f, scale %.0f, %d s measured\n", NSWidth(frame), NSHeight(frame),
            window.backingScaleFactor, samples);
    fprintf(gReport, "cpu overall %.2f%% of one core, peak %.2f%%, ceiling %.0f%%\n", overall, peak, maxPercent);
    if (maxPercent > 0.0 && overall > maxPercent) {
        fprintf(stderr, "FAIL the saver uses %.2f%% of one core on average, over the ceiling of %.0f%%\n", overall,
                maxPercent);
        return 1;
    }
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        gReport = stdout;
        if (argc < 5) {
            fprintf(stderr,
                    "usage: %s check <saver> <identifier> <class> <output-dir>\n"
                    "       %s video <saver> <identifier> <class> <seconds> <fps>   (raw RGBA 1512x982 on stdout)\n"
                    "       %s soak <saver> <identifier> <class> <seconds> [max-cpu-percent]\n",
                    argv[0], argv[0], argv[0]);
            return 2;
        }
        NSString *mode = @(argv[1]);
        if ([mode isEqualToString:@"video"]) {
            gReport = stderr;
        }
        [NSApplication sharedApplication];
        Class principal = LoadSaverClass(@(argv[2]), @(argv[3]), @(argv[4]));
        if (principal == Nil) {
            return 1;
        }
        if ([mode isEqualToString:@"check"] && argc == 6) {
            return RunChecks(principal, @(argv[5]));
        }
        if ([mode isEqualToString:@"video"] && argc == 7) {
            return RunVideo(principal, atof(argv[5]), atof(argv[6]));
        }
        if ([mode isEqualToString:@"soak"] && (argc == 6 || argc == 7)) {
            return RunSoak(principal, atof(argv[5]), argc == 7 ? atof(argv[6]) : 0.0);
        }
        fprintf(stderr, "unknown mode or wrong arguments\n");
        return 2;
    }
}
