#import "SIRinascimenclaudeLogos.h"

// Each outline is a list of commands: 0 move (x, y), 1 line (x, y), 2 curve (two control points, end point), 3 close.
// Converted from the SVG paths, centred on the origin and with y flipped up.
// The Yellow Tech badge, from the official logo.
static const CGFloat kBadgePath[] = {
    0, 0.92960, -0.17000, 2, 1.02347, -0.07613, 1.02347, 0.07613, 0.92960, 0.17000,
    2, 0.83227, 0.26733, 0.77747, 0.39947, 0.77747, 0.53720, 2, 0.77747, 0.67000,
    0.66987, 0.77760, 0.53707, 0.77760, 2, 0.39933, 0.77760, 0.26733, 0.83227, 0.16987,
    0.92973, 2, 0.07600, 1.02360, -0.07627, 1.02360, -0.17013, 0.92973, 2, -0.26747,
    0.83240, -0.39960, 0.77760, -0.53733, 0.77760, 2, -0.67013, 0.77760, -0.77773, 0.67000,
    -0.77773, 0.53720, 2, -0.77773, 0.39947, -0.83240, 0.26747, -0.92987, 0.17000, 2,
    -1.02373, 0.07613, -1.02373, -0.07613, -0.92987, -0.17000, 2, -0.83253, -0.26733, -0.77773,
    -0.39947, -0.77773, -0.53720, 2, -0.77773, -0.67000, -0.67013, -0.77760, -0.53733, -0.77760,
    2, -0.39960, -0.77760, -0.26760, -0.83227, -0.17013, -0.92973, 2, -0.07627, -1.02360,
    0.07600, -1.02360, 0.16987, -0.92973, 2, 0.26720, -0.83240, 0.39933, -0.77760, 0.53707,
    -0.77760, 2, 0.66987, -0.77760, 0.77747, -0.67000, 0.77747, -0.53720, 2, 0.77747,
    -0.39947, 0.83213, -0.26747, 0.92960, -0.17000, 3,
};
static const CGFloat kStarPath[] = {
    0, 0.50000, -0.00000, 2, 0.50000, -0.00000, 0.50000, -0.00027, 0.50000, -0.00027,
    2, 0.50000, -0.01800, 0.48920, -0.03400, 0.47307, -0.04147, 2, 0.30160, -0.12080,
    0.12067, -0.30160, 0.04133, -0.47320, 2, 0.03387, -0.48933, 0.01800, -0.50013, 0.00027,
    -0.50013, 2, 0.00027, -0.50013, 0.00000, -0.50013, 0.00000, -0.50013, 2, 0.00000,
    -0.50013, -0.00027, -0.50013, -0.00027, -0.50013, 2, -0.01800, -0.50013, -0.03400, -0.48933,
    -0.04133, -0.47320, 2, -0.12067, -0.30173, -0.30147, -0.12080, -0.47307, -0.04147, 2,
    -0.48920, -0.03400, -0.50000, -0.01813, -0.50000, -0.00040, 2, -0.50000, -0.00040, -0.50000,
    -0.00013, -0.50000, -0.00013, 2, -0.50000, -0.00013, -0.50000, 0.00013, -0.50000, 0.00013,
    2, -0.50000, 0.01787, -0.48920, 0.03387, -0.47307, 0.04120, 2, -0.30160, 0.12053,
    -0.12067, 0.30133, -0.04133, 0.47293, 2, -0.03387, 0.48907, -0.01800, 0.49987, -0.00027,
    0.49987, 2, -0.00027, 0.49987, 0.00000, 0.49987, 0.00000, 0.49987, 2, 0.00000,
    0.49987, 0.00027, 0.49987, 0.00027, 0.49987, 2, 0.01800, 0.49987, 0.03400, 0.48907,
    0.04133, 0.47293, 2, 0.12067, 0.30147, 0.30147, 0.12053, 0.47307, 0.04120, 2,
    0.48920, 0.03373, 0.50000, 0.01787, 0.50000, -0.00000, 2, 0.50000, -0.00000, 0.50000,
    -0.00027, 0.50000, -0.00027, 3,
};
// The Claude spark, from the Simple Icons set.
static const CGFloat kSparkPath[] = {
    0, -0.60713, -0.32963, 1, -0.21402, -0.10903, 1, -0.20743, -0.08981, 1,
    -0.21402, -0.07918, 1, -0.23324, -0.07918, 1, -0.29902, -0.07513, 1, -0.52365,
    -0.06906, 1, -0.71844, -0.06097, 1, -0.90716, -0.05085, 1, -0.95472, -0.04073,
    1, -0.99924, 0.01796, 1, -0.99469, 0.04731, 1, -0.95472, 0.07412, 1,
    -0.89755, 0.06906, 1, -0.77106, 0.06046, 1, -0.58133, 0.04731, 1, -0.44372,
    0.03921, 1, -0.23982, 0.01796, 1, -0.20743, 0.01796, 1, -0.20288, 0.03112,
    1, -0.21402, 0.03921, 1, -0.22262, 0.04731, 1, -0.41892, 0.18037, 1,
    -0.63142, 0.32102, 1, -0.74272, 0.40197, 1, -0.80292, 0.44296, 1, -0.83328,
    0.48141, 1, -0.84643, 0.56539, 1, -0.79179, 0.62560, 1, -0.71843, 0.62054,
    1, -0.69972, 0.61548, 1, -0.62534, 0.55832, 1, -0.46647, 0.43537, 1,
    -0.25903, 0.28257, 1, -0.22867, 0.25728, 1, -0.21653, 0.26587, 1, -0.21502,
    0.27194, 1, -0.22868, 0.29472, 1, -0.34151, 0.49861, 1, -0.46192, 0.70605,
    1, -0.51555, 0.79205, 1, -0.52972, 0.84367, 2, -0.53478, 0.86492, -0.53832,
    0.88262, -0.53832, 0.90438, 1, -0.47608, 0.98887, 1, -0.44169, 1.00000, 1,
    -0.35872, 0.98887, 1, -0.32380, 0.95852, 1, -0.27220, 0.84062, 1, -0.18872,
    0.65494, 1, -0.05919, 0.40247, 1, -0.02125, 0.32760, 1, -0.00101, 0.25828,
    1, 0.00657, 0.23703, 1, 0.01973, 0.23703, 1, 0.01973, 0.24917, 1,
    0.03036, 0.39134, 1, 0.05009, 0.56590, 1, 0.06932, 0.79054, 1, 0.07589,
    0.85378, 1, 0.10726, 0.92967, 1, 0.16949, 0.97066, 1, 0.21806, 0.94738,
    1, 0.25803, 0.89022, 1, 0.25247, 0.85327, 1, 0.22869, 0.69897, 1,
    0.18214, 0.45712, 1, 0.15178, 0.29522, 1, 0.16949, 0.29522, 1, 0.18973,
    0.31546, 1, 0.27169, 0.42423, 1, 0.40931, 0.59626, 1, 0.47002, 0.66456,
    1, 0.54086, 0.73994, 1, 0.58639, 0.77587, 1, 0.67240, 0.77587, 1,
    0.73565, 0.68176, 1, 0.70732, 0.58462, 1, 0.61877, 0.47230, 1, 0.54541,
    0.37718, 1, 0.44017, 0.23552, 1, 0.37440, 0.12218, 1, 0.38047, 0.11307,
    1, 0.39616, 0.11460, 1, 0.63395, 0.16518, 1, 0.76246, 0.18847, 1,
    0.91576, 0.21477, 1, 0.98508, 0.18239, 1, 0.99266, 0.14951, 1, 0.96534,
    0.08222, 1, 0.80143, 0.04174, 1, 0.60916, 0.00329, 1, 0.32279, -0.06451,
    1, 0.31925, -0.06704, 1, 0.32330, -0.07210, 1, 0.45232, -0.08424, 1,
    0.50747, -0.08728, 1, 0.64255, -0.08728, 1, 0.89401, -0.10600, 1, 0.95978,
    -0.14950, 1, 0.99924, -0.20263, 1, 0.99266, -0.24311, 1, 0.89148, -0.29472,
    1, 0.75487, -0.26233, 1, 0.43612, -0.18644, 1, 0.32684, -0.15912, 1,
    0.31166, -0.15912, 1, 0.31166, -0.16823, 1, 0.40273, -0.25728, 1, 0.56969,
    -0.40804, 1, 0.77865, -0.60233, 1, 0.78928, -0.65039, 1, 0.76246, -0.68834,
    1, 0.73413, -0.68429, 1, 0.55047, -0.54617, 1, 0.47963, -0.48393, 1,
    0.31925, -0.34885, 1, 0.30863, -0.34885, 1, 0.30863, -0.36302, 1, 0.34556,
    -0.41715, 1, 0.54086, -0.71060, 1, 0.55098, -0.80066, 1, 0.53681, -0.83000,
    1, 0.48622, -0.84771, 1, 0.43056, -0.83759, 1, 0.31622, -0.67721, 1,
    0.19833, -0.49658, 1, 0.10322, -0.33468, 1, 0.09158, -0.34127, 1, 0.03541,
    -0.94587, 1, 0.00911, -0.97673, 1, -0.05161, -1.00000, 1, -0.10220, -0.96155,
    1, -0.12902, -0.89932, 1, -0.10220, -0.77637, 1, -0.06982, -0.61599, 1,
    -0.04351, -0.48849, 1, -0.01973, -0.33012, 1, -0.00557, -0.27751, 1, -0.00657,
    -0.27397, 1, -0.01822, -0.27548, 1, -0.13762, -0.43942, 1, -0.31925, -0.68480,
    1, -0.46294, -0.83860, 1, -0.49734, -0.85227, 1, -0.55704, -0.82140, 1,
    -0.55148, -0.76625, 1, -0.51808, -0.71718, 1, -0.31925, -0.46420, 1, -0.19934,
    -0.30737, 1, -0.12192, -0.21680, 1, -0.12244, -0.20364, 1, -0.12699, -0.20364,
    1, -0.65520, -0.54668, 1, -0.74931, -0.55882, 1, -0.78978, -0.52087, 1,
    -0.78472, -0.45864, 1, -0.76549, -0.43840, 1, -0.60662, -0.32912, 3,
};

static CGMutablePathRef CreatePath(const CGFloat *commands, size_t count, CGAffineTransform transform) {
    CGMutablePathRef path = CGPathCreateMutable();
    size_t i = 0;
    while (i < count) {
        NSInteger command = (NSInteger)commands[i];
        i += 1;
        if (command == 0 && i + 2 <= count) {
            CGPathMoveToPoint(path, &transform, commands[i], commands[i + 1]);
            i += 2;
        } else if (command == 1 && i + 2 <= count) {
            CGPathAddLineToPoint(path, &transform, commands[i], commands[i + 1]);
            i += 2;
        } else if (command == 2 && i + 6 <= count) {
            CGPathAddCurveToPoint(path, &transform, commands[i], commands[i + 1], commands[i + 2], commands[i + 3],
                                  commands[i + 4], commands[i + 5]);
            i += 6;
        } else {
            CGPathCloseSubpath(path);
        }
    }
    return path;
}

CGMutablePathRef SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogo logo, CGAffineTransform transform) {
    switch (logo) {
        case SIRinascimenclaudeLogoRosette:
            return CreatePath(kBadgePath, sizeof(kBadgePath) / sizeof(kBadgePath[0]), transform);
        case SIRinascimenclaudeLogoStar:
            return CreatePath(kStarPath, sizeof(kStarPath) / sizeof(kStarPath[0]), transform);
        case SIRinascimenclaudeLogoSpark:
            return CreatePath(kSparkPath, sizeof(kSparkPath) / sizeof(kSparkPath[0]), transform);
    }
    return CGPathCreateMutable();
}

static void Emit(CGPoint point, CGPoint *points, NSInteger capacity, NSInteger *written) {
    if (points != NULL && *written < capacity) {
        points[*written] = point;
    }
    *written += 1;
}

static NSInteger Flatten(const CGFloat *commands, size_t count, NSInteger steps, CGPoint *points, NSInteger capacity) {
    NSInteger written = 0;
    CGPoint first = CGPointZero;
    CGPoint current = CGPointZero;
    size_t i = 0;
    while (i < count) {
        NSInteger command = (NSInteger)commands[i];
        i += 1;
        if (command == 0 && i + 2 <= count) {
            current = CGPointMake(commands[i], commands[i + 1]);
            first = current;
            Emit(current, points, capacity, &written);
            i += 2;
        } else if (command == 1 && i + 2 <= count) {
            current = CGPointMake(commands[i], commands[i + 1]);
            Emit(current, points, capacity, &written);
            i += 2;
        } else if (command == 2 && i + 6 <= count) {
            CGPoint c1 = CGPointMake(commands[i], commands[i + 1]);
            CGPoint c2 = CGPointMake(commands[i + 2], commands[i + 3]);
            CGPoint end = CGPointMake(commands[i + 4], commands[i + 5]);
            for (NSInteger k = 1; k <= steps; k++) {
                CGFloat t = (CGFloat)k / steps;
                CGFloat u = 1.0 - t;
                CGFloat a = u * u * u;
                CGFloat b = 3.0 * u * u * t;
                CGFloat c = 3.0 * u * t * t;
                CGFloat d = t * t * t;
                Emit(CGPointMake(a * current.x + b * c1.x + c * c2.x + d * end.x,
                                 a * current.y + b * c1.y + c * c2.y + d * end.y),
                     points, capacity, &written);
            }
            current = end;
            i += 6;
        } else {
            if (current.x != first.x || current.y != first.y) {
                Emit(first, points, capacity, &written);
            }
            current = first;
        }
    }
    return written;
}

NSInteger SIRinascimenclaudeFlattenLogo(SIRinascimenclaudeLogo logo, NSInteger steps, CGPoint *points,
                                        NSInteger capacity) {
    switch (logo) {
        case SIRinascimenclaudeLogoRosette:
            return Flatten(kBadgePath, sizeof(kBadgePath) / sizeof(kBadgePath[0]), steps, points, capacity);
        case SIRinascimenclaudeLogoStar:
            return Flatten(kStarPath, sizeof(kStarPath) / sizeof(kStarPath[0]), steps, points, capacity);
        case SIRinascimenclaudeLogoSpark:
            return Flatten(kSparkPath, sizeof(kSparkPath) / sizeof(kSparkPath[0]), steps, points, capacity);
    }
    return 0;
}
