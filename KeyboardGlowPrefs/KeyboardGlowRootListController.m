#import "KeyboardGlowRootListController.h"
#import "KeyboardGlowPreferences.h"
#import "KeyboardGlowPolicy.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <math.h>

static BOOL keyboardglow_panelIsColorKey(NSString *key) {
    return [key isEqualToString:@"returnColor"];
}

static BOOL keyboardglow_panelIsValidTitle(id value) {
    if (![value isKindOfClass:[NSString class]]) return NO;
    NSString *title = value;
    return title.length <= 24 &&
        [title rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location == NSNotFound &&
        [title rangeOfCharacterFromSet:[NSCharacterSet controlCharacterSet]].location == NSNotFound;
}

static NSString *keyboardglow_panelCanonicalHex(id value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *hex = value;
    if (!hex.length) return @"";
    NSUInteger length = hex.length;
    if ((length != 7 && length != 9) || ![hex hasPrefix:@"#"]) return nil;
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"];
    if ([hex rangeOfCharacterFromSet:digits.invertedSet options:0 range:NSMakeRange(1, length - 1)].location != NSNotFound) {
        return nil;
    }
    return hex.uppercaseString;
}

static UIColor *keyboardglow_panelColorFromHex(id value) {
    NSString *hex = keyboardglow_panelCanonicalHex(value);
    if (hex.length < 7) return nil;
    uint32_t rgba = 0;
    if (![hex canBeConvertedToEncoding:NSASCIIStringEncoding] ||
        !keyboardglow_parseRGBA(hex.UTF8String, (unsigned)hex.length, &rgba)) return nil;
    return [UIColor colorWithRed:(CGFloat)(rgba >> 24) / 255.0
                           green:(CGFloat)((rgba >> 16) & 0xff) / 255.0
                            blue:(CGFloat)((rgba >> 8) & 0xff) / 255.0
                           alpha:(CGFloat)(rgba & 0xff) / 255.0];
}

static unsigned int keyboardglow_panelColorByte(CGFloat component) {
    return (unsigned int)lround(MIN(MAX(component, 0.0), 1.0) * 255.0);
}

static NSString *keyboardglow_panelHexFromColor(UIColor *color) {
    CGFloat red = 0, green = 0, blue = 0, alpha = 1;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) {
        if (![color getWhite:&red alpha:&alpha]) return nil;
        green = blue = red;
    }
    if (!isfinite(red) || !isfinite(green) || !isfinite(blue) || !isfinite(alpha)) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X%02X", keyboardglow_panelColorByte(red),
        keyboardglow_panelColorByte(green), keyboardglow_panelColorByte(blue), keyboardglow_panelColorByte(alpha)];
}

static UIColor *keyboardglow_accentColor(PSSpecifier *specifier) {
    return keyboardglow_panelColorFromHex([specifier propertyForKey:@"accentColor"]) ?: UIColor.systemTealColor;
}

static UIBarButtonItem *keyboardglow_panelButton(NSString *title, void (^handler)(void)) {
    UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *action) {
        handler();
    }];
    return [[UIBarButtonItem alloc] initWithPrimaryAction:action];
}

static void keyboardglow_panelAlert(UIViewController *presenter, NSString *title, NSString *message) {
    if (!presenter) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@implementation KeyboardGlowRootListController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"KeyboardGlowRoot" target:self] mutableCopy];
        NSString *diagnosticPath = keyboardglow_diagnosticLogPath() ?: @"<路径不可用>";
        for (PSSpecifier *spec in _specifiers) {
            if ([[spec propertyForKey:@"id"] isEqualToString:@"keyboardglow_diagnosticLogPath"])
                [spec setProperty:diagnosticPath forKey:@"label"];
        }
        NSError *snapshotError = nil;
        if (!keyboardglow_seedSharedSnapshotIfNeeded(&snapshotError) && snapshotError) {
            NSLog(@"[KeyboardGlow] shared settings snapshot unavailable: %@", snapshotError.domain);
        }
        BOOL enabled = NO;
        for (PSSpecifier *spec in _specifiers) {
            if ([[spec propertyForKey:@"key"] isEqualToString:@"enabled"]) {
                enabled = [[self readPreferenceValue:spec] boolValue];
                break;
            }
        }
        for (PSSpecifier *spec in _specifiers) {
            NSString *key = [spec propertyForKey:@"key"];
            if (key.length && ![key isEqualToString:@"enabled"]) {
                [spec setProperty:@(enabled) forKey:@"enabled"];
            }
        }
    }
    return _specifiers;
}

- (BOOL)keyboardglow_canEditSpecifier:(PSSpecifier *)specifier {
    NSNumber *enabled = [specifier propertyForKey:@"enabled"];
    return !enabled || enabled.boolValue;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return nil;
    NSDictionary *stored = keyboardglow_readPreferences();
    id value = stored[key];
    if ([key isEqualToString:@"returnColor"] && !value) {
        NSString *legacySearch = keyboardglow_panelCanonicalHex(stored[@"searchColor"]);
        NSString *legacyDone = keyboardglow_panelCanonicalHex(stored[@"doneColor"]);
        value = legacySearch.length ? legacySearch : (legacyDone.length ? legacyDone : nil);
    }
    if (keyboardglow_panelIsColorKey(key)) {
        value = keyboardglow_panelCanonicalHex(value);
    } else if ([key isEqualToString:@"spaceTitle"]) {
        if (!keyboardglow_panelIsValidTitle(value)) value = nil;
    } else if (![value isKindOfClass:[NSNumber class]]) {
        value = nil;
    }
    return value ?: [specifier propertyForKey:@"default"];
}

- (void)keyboardglow_exportDiagnosticLog:(PSSpecifier *)specifier {
    NSString *path = keyboardglow_diagnosticLogPath();
    if (!path.length || ![NSFileManager.defaultManager fileExistsAtPath:path]) {
        keyboardglow_panelAlert(self, @"还没有诊断日志", @"先打开诊断模式，在键盘中复现一次问题，再回来点“分享诊断日志”。");
        return;
    }
    NSURL *fileURL = [NSURL fileURLWithPath:path isDirectory:NO];
    UIActivityViewController *activity = [[UIActivityViewController alloc]
        initWithActivityItems:@[fileURL] applicationActivities:nil];
    UIPopoverPresentationController *popover = activity.popoverPresentationController;
    if (popover) {
        popover.sourceView = self.table;
        popover.sourceRect = CGRectMake(CGRectGetMidX(self.table.bounds), CGRectGetMidY(self.table.bounds), 1, 1);
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length || ![self keyboardglow_canEditSpecifier:specifier]) return;
    if (keyboardglow_panelIsColorKey(key)) {
        value = keyboardglow_panelCanonicalHex(value);
    } else if ([key isEqualToString:@"spaceTitle"]) {
        if (!keyboardglow_panelIsValidTitle(value)) return;
    } else {
        if (![value isKindOfClass:[NSNumber class]]) return;
        value = @([value boolValue]);
    }
    if (!value) return;

    NSError *error = nil;
    BOOL saved = keyboardglow_writePreference(key, value, &error);
    if (!saved) {
        keyboardglow_panelAlert(self, @"设置未保存", error.localizedDescription ?: @"请检查配置文件路径和写入权限。");
    } else if ([key isEqualToString:@"enabled"]) {
        BOOL enabled = [value boolValue];
        for (PSSpecifier *item in _specifiers) {
            NSString *itemKey = [item propertyForKey:@"key"];
            if (itemKey.length && ![itemKey isEqualToString:@"enabled"]) {
                [item setProperty:@(enabled) forKey:@"enabled"];
            }
        }
    }
    [self reloadSpecifiers];
}

// 递归把系统开关染成主题色（PSSwitchCell 是枚举值，无法子类化）。
- (void)keyboardglow_applySwitchTint:(UIView *)view tint:(UIColor *)tint {
    if ([view isKindOfClass:[UISwitch class]]) ((UISwitch *)view).onTintColor = tint;
    for (UIView *sub in view.subviews) {
        [self keyboardglow_applySwitchTint:sub tint:tint];
    }
}

// 每行左侧的 SF Symbols 图标（plist 中 sfIcon 指定名称，如 "power"）。
// 同一 cell 复用同一个 imageView，避免重复添加。
static const NSInteger keyboardglow_sfIconTag = 0x58465349; // 'XFSI'

- (void)keyboardglow_applySFIcon:(UITableViewCell *)cell specifier:(PSSpecifier *)specifier {
    NSString *symbolName = [specifier propertyForKey:@"sfIcon"];
    UIImageView *iconView = (UIImageView *)[cell.contentView viewWithTag:keyboardglow_sfIconTag];

    if (![symbolName isKindOfClass:[NSString class]] || [symbolName length] == 0) {
        [iconView removeFromSuperview];
        cell.indentationLevel = 0;
        return;
    }

    if (![iconView isKindOfClass:[UIImageView class]]) {
        iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        iconView.tag = keyboardglow_sfIconTag;
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        [cell.contentView addSubview:iconView];
    }

    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIImage *image = [UIImage systemImageNamed:symbolName withConfiguration:configuration];
    iconView.image = [image imageWithTintColor:UIColor.whiteColor
                                 renderingMode:UIImageRenderingModeAlwaysOriginal];
    iconView.backgroundColor = keyboardglow_accentColor(specifier);
    iconView.layer.cornerRadius = 7.0;
    iconView.layer.cornerCurve = kCACornerCurveContinuous;
    iconView.layer.masksToBounds = YES;
    iconView.contentMode = UIViewContentModeCenter;
    iconView.frame = CGRectMake(16.0, (CGRectGetHeight(cell.contentView.bounds) - 28.0) / 2.0,
                                28.0, 28.0);
    // 让系统把标题右移，给图标让位。
    cell.indentationWidth = 34.0;
    cell.indentationLevel = 1;
}

// 保留模板的分组标题样式。
- (void)keyboardglow_applyCardStyle:(UITableViewCell *)cell {
    cell.textLabel.textColor = [UIColor secondaryLabelColor];
    cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    UIView *background = cell.backgroundView;
    if (background) {
        background.layer.cornerRadius = 12.0;
        background.layer.cornerCurve = kCACornerCurveContinuous;
        background.layer.masksToBounds = YES;
    }
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
    forRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([PSListController instancesRespondToSelector:_cmd]) {
        [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
    }
    PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
    if (!spec) return;
    if (spec.cellType == PSGroupCell) {
        [self keyboardglow_applyCardStyle:cell];
        return;
    }

    BOOL enabled = [self keyboardglow_canEditSpecifier:spec];
    cell.userInteractionEnabled = enabled;
    cell.contentView.alpha = enabled ? 1.0 : 0.48;
    cell.accessoryView.alpha = cell.contentView.alpha;
    cell.tintAdjustmentMode = enabled ? UIViewTintAdjustmentModeNormal : UIViewTintAdjustmentModeDimmed;
    [self keyboardglow_applySwitchTint:cell tint:keyboardglow_accentColor(spec)];
    [self keyboardglow_applySFIcon:cell specifier:spec];
    cell.textLabel.textColor = UIColor.labelColor;
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightRegular];
    if (spec.cellType == PSTitleValueCell) {
        NSString *value = [self readPreferenceValue:spec];
        cell.detailTextLabel.text = value.length ? value : @"原样";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
    if (!spec) return 48.0;
    if (spec.cellType == PSGroupCell) return 34.0;
    if (spec.cellType == PSSwitchCell) return 52.0;
    return 48.0;
}

- (NSIndexPath *)tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
    if (![self keyboardglow_canEditSpecifier:spec]) return nil;
    if (spec.cellType == PSTitleValueCell) return indexPath;
    if ([PSListController instancesRespondToSelector:_cmd]) {
        return [super tableView:tableView willSelectRowAtIndexPath:indexPath];
    }
    return indexPath;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
    if (spec.cellType != PSTitleValueCell) {
        if ([PSListController instancesRespondToSelector:_cmd]) {
            [super tableView:tableView didSelectRowAtIndexPath:indexPath];
        }
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.presentedViewController || ![self keyboardglow_canEditSpecifier:spec]) return;
    NSString *key = [spec propertyForKey:@"key"];
    if ([key isEqualToString:@"spaceTitle"]) {
        [self keyboardglow_editSpaceTitle:spec];
    } else if (keyboardglow_panelIsColorKey(key)) {
        [self keyboardglow_editColor:spec];
    }
}

- (void)keyboardglow_presentEditor:(UIViewController *)editor specifier:(PSSpecifier *)spec
                         saveTitle:(NSString *)saveTitle validationMessage:(NSString *)message
                             value:(NSString *(^)(void))value {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:editor];
    navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    navigation.toolbarHidden = NO;
    navigation.view.tintColor = keyboardglow_accentColor(spec);
    editor.title = spec.name;

    __weak KeyboardGlowRootListController *weakSelf = self;
    __weak UINavigationController *weakNavigation = navigation;
    void (^finish)(NSString *) = ^(NSString *result) {
        UINavigationController *nav = weakNavigation;
        if (!nav || nav.isBeingDismissed) return;
        [nav dismissViewControllerAnimated:YES completion:^{
            if (result) [weakSelf setPreferenceValue:result specifier:spec];
        }];
    };
    editor.navigationItem.leftBarButtonItem = keyboardglow_panelButton(@"取消", ^{ finish(nil); });
    editor.navigationItem.rightBarButtonItem = keyboardglow_panelButton(saveTitle, ^{
        NSString *result = value();
        if (result) finish(result);
        else keyboardglow_panelAlert(weakNavigation.topViewController, @"无法保存", message);
    });
    editor.toolbarItems = @[ [UIBarButtonItem flexibleSpaceItem],
        keyboardglow_panelButton(@"恢复原样", ^{ finish(@""); }), [UIBarButtonItem flexibleSpaceItem] ];
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)keyboardglow_editSpaceTitle:(PSSpecifier *)spec {
    UIViewController *editor = [UIViewController new];
    editor.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UITextField *field = [UITextField new];
    field.borderStyle = UITextBorderStyleRoundedRect;
    field.text = [self readPreferenceValue:spec];
    field.placeholder = @"留空使用系统标签";
    field.accessibilityLabel = spec.name;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.spellCheckingType = UITextSpellCheckingTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    field.adjustsFontForContentSizeCategory = YES;

    NSString *message = @"最多 24 个 UTF-16 单元，不可换行或包含控制字符。";
    UILabel *hint = [UILabel new];
    hint.text = message;
    hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    hint.adjustsFontForContentSizeCategory = YES;
    hint.textColor = UIColor.secondaryLabelColor;
    hint.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[field, hint]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [editor.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:editor.view.safeAreaLayoutGuide.topAnchor constant:24.0],
        [stack.leadingAnchor constraintEqualToAnchor:editor.view.layoutMarginsGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:editor.view.layoutMarginsGuide.trailingAnchor],
        [field.heightAnchor constraintGreaterThanOrEqualToConstant:44.0]
    ]];
    [self keyboardglow_presentEditor:editor specifier:spec saveTitle:@"保存" validationMessage:message value:^NSString *{
        [field unmarkText];
        NSString *text = field.text ?: @"";
        return keyboardglow_panelIsValidTitle(text) ? text : nil;
    }];
}

- (void)keyboardglow_editColor:(PSSpecifier *)spec {
    UIViewController *editor = [UIViewController new];
    editor.view.backgroundColor = UIColor.systemBackgroundColor;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = YES;
    picker.selectedColor = keyboardglow_panelColorFromHex([self readPreferenceValue:spec]) ?: UIColor.systemBlueColor;

    // 设置页自己的确认按钮不依赖颜色选择器的关闭行为或变更回调。
    [editor addChildViewController:picker];
    picker.view.translatesAutoresizingMaskIntoConstraints = NO;
    [editor.view addSubview:picker.view];
    UILayoutGuide *area = editor.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [picker.view.topAnchor constraintEqualToAnchor:area.topAnchor],
        [picker.view.bottomAnchor constraintEqualToAnchor:area.bottomAnchor],
        [picker.view.leadingAnchor constraintEqualToAnchor:area.leadingAnchor],
        [picker.view.trailingAnchor constraintEqualToAnchor:area.trailingAnchor]
    ]];
    [picker didMoveToParentViewController:editor];
    [self keyboardglow_presentEditor:editor specifier:spec saveTitle:@"使用此颜色"
        validationMessage:@"所选颜色无法转换为 RGB，请选择其他颜色。" value:^NSString *{
            return keyboardglow_panelHexFromColor(picker.selectedColor);
        }];
}

@end
