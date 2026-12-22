#import "MiOSTheme.h"

@implementation MiOSTheme

+ (UIColor *)primaryBackground {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.045 green:0.045 blue:0.055 alpha:1.0]
            : [UIColor colorWithRed:0.96 green:0.96 blue:0.97 alpha:1.0];
    }];
}

+ (UIColor *)secondaryBackground {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.10 green:0.10 blue:0.14 alpha:1.0]
            : [UIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:1.0];
    }];
}

+ (UIColor *)cardBackground {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:1.0]
            : [UIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:1.0];
    }];
}

+ (UIColor *)accentColor {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:1.0 green:0.64 blue:0.34 alpha:1]
            : [UIColor colorWithRed:0.78 green:0.32 blue:0.08 alpha:1];
    }];
}

+ (UIColor *)accentGradientEnd {
    return [UIColor colorWithRed:0.90 green:0.42 blue:0.20 alpha:1.0];
}

+ (UIColor *)primaryText {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor whiteColor]
            : [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:1.0];
    }];
}

+ (UIColor *)secondaryText {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:0.6 alpha:1.0]
            : [UIColor colorWithWhite:0.45 alpha:1.0];
    }];
}

+ (UIColor *)tertiaryText {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:0.4 alpha:1.0]
            : [UIColor colorWithWhite:0.65 alpha:1.0];
    }];
}

+ (UIColor *)separator {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:1.0 alpha:0.08]
            : [UIColor colorWithWhite:0.0 alpha:0.08];
    }];
}

+ (UIColor *)destructive {
    return [UIColor systemRedColor];
}

+ (UIColor *)success {
    return [UIColor systemGreenColor];
}

+ (UIColor *)warning {
    return [UIColor systemOrangeColor];
}

+ (UIFont *)titleFont {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle1] scaledFontForFont:[UIFont systemFontOfSize:28 weight:UIFontWeightBold]];
}

+ (UIFont *)headlineFont {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
}

+ (UIFont *)bodyFont {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightRegular]];
}

+ (UIFont *)captionFont {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont systemFontOfSize:13 weight:UIFontWeightRegular]];
}

+ (UIFont *)monoFont {
    return [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
}

+ (CGFloat)cornerRadius {
    return 14.0;
}

+ (CGFloat)cardCornerRadius {
    return 18.0;
}

+ (CGFloat)cardPadding {
    return 16.0;
}

+ (void)styleNavigationBar:(UINavigationBar *)bar {
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithDefaultBackground];
    appearance.backgroundColor = [self primaryBackground];
    appearance.shadowColor = [UIColor clearColor];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [self primaryText]};
    appearance.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [self primaryText]};
    bar.tintColor = [self accentColor];
    bar.standardAppearance = appearance;
    bar.scrollEdgeAppearance = appearance;
    bar.compactAppearance = appearance;
}

+ (CAGradientLayer *)accentGradientForBounds:(CGRect)bounds {
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.frame = bounds;
    gradient.colors = @[(id)[self accentColor].CGColor, (id)[self accentGradientEnd].CGColor];
    gradient.startPoint = CGPointMake(0, 0.5);
    gradient.endPoint = CGPointMake(1, 0.5);
    gradient.cornerRadius = bounds.size.height / 2.0;
    return gradient;
}

@end
