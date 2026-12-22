#import "MiOSHeroBannerView.h"
#import "../UI/MiOSTheme.h"

@implementation MiOSHeroBannerView {
    UILabel *_statusLabel;
    UISwitch *_masterToggle;
    UIView *_statusDot;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) [self setupView];
    return self;
}
- (void)setupView {
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.backgroundColor = [MiOSTheme cardBackground];
    self.layer.cornerRadius = 20;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = [MiOSTheme separator].CGColor;

    UILabel *eyebrow = [UILabel new];
    eyebrow.text = @"MIOS CONTROL";
    eyebrow.font = [MiOSTheme captionFont];
    eyebrow.textColor = [MiOSTheme accentColor];
    eyebrow.adjustsFontForContentSizeCategory = YES;
    UILabel *title = [UILabel new];
    title.text = @"Container profiles";
    title.font = [MiOSTheme titleFont];
    title.textColor = [MiOSTheme primaryText];
    title.numberOfLines = 0;
    title.adjustsFontForContentSizeCategory = YES;
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"A device, system and location for each container.";
    subtitle.font = [MiOSTheme bodyFont];
    subtitle.textColor = [MiOSTheme secondaryText];
    subtitle.numberOfLines = 0;
    subtitle.adjustsFontForContentSizeCategory = YES;

    _statusDot = [UIView new];
    _statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    _statusDot.layer.cornerRadius = 4;
    [_statusDot.widthAnchor constraintEqualToConstant:8].active = YES;
    [_statusDot.heightAnchor constraintEqualToConstant:8].active = YES;
    _statusLabel = [UILabel new];
    _statusLabel.font = [MiOSTheme captionFont];
    _statusLabel.textColor = [MiOSTheme primaryText];
    _statusLabel.numberOfLines = 0;
    _statusLabel.adjustsFontForContentSizeCategory = YES;
    _masterToggle = [UISwitch new];
    _masterToggle.onTintColor = [MiOSTheme accentColor];
    _masterToggle.accessibilityLabel = @"Enable miOS";
    _masterToggle.accessibilityHint = @"Reopen configured apps after changing this setting.";
    [_masterToggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    [_masterToggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *status = [[UIStackView alloc] initWithArrangedSubviews:@[_statusDot, _statusLabel, _masterToggle]];
    status.axis = UILayoutConstraintAxisHorizontal;
    status.alignment = UIStackViewAlignmentCenter;
    status.spacing = 10;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, subtitle, status]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    [stack setCustomSpacing:22 afterView:subtitle];
    [self addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-22]
    ]];
}
- (void)setEnabled:(BOOL)enabled animated:(BOOL)animated {
    _isEnabled = enabled;
    [_masterToggle setOn:enabled animated:animated && !UIAccessibilityIsReduceMotionEnabled()];
    _statusLabel.text = enabled ? @"Enabled for selected apps" : @"miOS is paused";
    _statusDot.backgroundColor = enabled ? [MiOSTheme success] : [MiOSTheme tertiaryText];
}
- (void)toggleChanged:(UISwitch *)sender {
    [self setEnabled:sender.on animated:YES];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    if (_onToggle) _onToggle(sender.on);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    self.layer.borderColor = [[MiOSTheme separator] resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}
@end
