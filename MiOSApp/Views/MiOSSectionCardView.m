#import "MiOSSectionCardView.h"
#import "../UI/MiOSTheme.h"

@implementation MiOSSectionCardView {
    UILabel *_headerLabel;
}

- (instancetype)initWithTitle:(NSString *)title {
    if (self = [super initWithFrame:CGRectZero]) {
        _sectionTitle = title;
        [self setupView];
    }
    return self;
}

- (void)setupView {
    self.translatesAutoresizingMaskIntoConstraints = NO;

    _headerLabel = [[UILabel alloc] init];
    _headerLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _headerLabel.text = _sectionTitle;
    _headerLabel.font = [MiOSTheme headlineFont];
    _headerLabel.textColor = [MiOSTheme secondaryText];
    _headerLabel.adjustsFontForContentSizeCategory = YES;
    _headerLabel.numberOfLines = 0;
    _headerLabel.hidden = (_sectionTitle.length == 0);
    [self addSubview:_headerLabel];

    UIView *cardBg = [[UIView alloc] init];
    cardBg.translatesAutoresizingMaskIntoConstraints = NO;
    cardBg.backgroundColor = [MiOSTheme cardBackground];
    cardBg.layer.cornerRadius = [MiOSTheme cardCornerRadius];
    cardBg.layer.cornerCurve = kCACornerCurveContinuous;
    cardBg.layer.borderColor = [MiOSTheme separator].CGColor;
    cardBg.layer.borderWidth = 0.5;
    cardBg.clipsToBounds = YES;
    [self addSubview:cardBg];

    _contentStack = [[UIStackView alloc] init];
    _contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    _contentStack.axis = UILayoutConstraintAxisVertical;
    _contentStack.spacing = 0;
    [cardBg addSubview:_contentStack];

    CGFloat headerHeight = _sectionTitle.length > 0 ? 24 : 0;

    [NSLayoutConstraint activateConstraints:@[
        [_headerLabel.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_headerLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:4],
        [_headerLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-4],
        [_headerLabel.heightAnchor constraintGreaterThanOrEqualToConstant:headerHeight],
        [cardBg.topAnchor constraintEqualToAnchor:_headerLabel.bottomAnchor constant:_sectionTitle.length > 0 ? 8 : 0],
        [cardBg.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [cardBg.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [cardBg.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_contentStack.topAnchor constraintEqualToAnchor:cardBg.topAnchor],
        [_contentStack.leadingAnchor constraintEqualToAnchor:cardBg.leadingAnchor],
        [_contentStack.trailingAnchor constraintEqualToAnchor:cardBg.trailingAnchor],
        [_contentStack.bottomAnchor constraintEqualToAnchor:cardBg.bottomAnchor],
    ]];
}

- (void)addCellView:(UIView *)cell {
    cell.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentStack addArrangedSubview:cell];
}

- (void)addSeparator {
    UIView *wrapper = [UIView new];
    wrapper.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [MiOSTheme separator];
    [wrapper addSubview:line];
    [_contentStack addArrangedSubview:wrapper];
    [NSLayoutConstraint activateConstraints:@[
        [wrapper.heightAnchor constraintEqualToConstant:0.5],
        [line.topAnchor constraintEqualToAnchor:wrapper.topAnchor],
        [line.bottomAnchor constraintEqualToAnchor:wrapper.bottomAnchor],
        [line.leadingAnchor constraintEqualToAnchor:wrapper.leadingAnchor constant:68],
        [line.trailingAnchor constraintEqualToAnchor:wrapper.trailingAnchor constant:-16]
    ]];
}

- (void)traitCollectionDidChange:(UITraitCollection *)prev {
    [super traitCollectionDidChange:prev];
    for (UIView *sub in self.subviews) {
        if ([sub isKindOfClass:[UIView class]] && sub != _headerLabel) {
            sub.layer.borderColor = [MiOSTheme separator].CGColor;
        }
    }
}

@end
