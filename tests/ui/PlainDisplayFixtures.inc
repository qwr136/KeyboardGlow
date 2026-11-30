// Logic fixtures for the real UIKBKeyDisplayContents field/getter shape. UIKit itself is real.
// This prefixed class models the declared object and scalar properties only; it does not
// implement Apple keyboard rendering behavior.
@interface KeyboardGlowUIKitKGUPlainDisplay : NSObject
@property(nonatomic,strong) NSString *displayString;
@property(nonatomic,strong) NSString *displayStringImage;
@property(nonatomic,strong) NSArray *secondaryDisplayStrings;
@property(nonatomic,strong) NSArray *secondaryDisplayStringImages;
@property(nonatomic,strong) NSArray *variantDisplayContents;
@property(nonatomic,strong) NSArray *highlightedVariantsList;
@property(nonatomic) long long displayPathType;
@property(nonatomic,strong) KeyboardGlowUIKitKGUPlainDisplay *fallbackContents;
@property(nonatomic,strong) NSString *bundlePathOverride;
@property(nonatomic) BOOL forceImageKeycap;
@property(nonatomic) BOOL stringKeycapOverImage;
@property(nonatomic) BOOL fillPath;
@property(nonatomic) BOOL force1xImages;
@property(nonatomic) BOOL flipImageHorizontally;
+ (instancetype)displayContents;
@end
@implementation KeyboardGlowUIKitKGUPlainDisplay
+ (instancetype)displayContents { return [self new]; }
@end
static void keyboardglow_uikitPlainDisplayCases(void) {
    keyboardglow_uikitCase(@"plain-display-clone-native-unmodified", ^{
        KeyboardGlowUIKitKGUPlainDisplay *native = [KeyboardGlowUIKitKGUPlainDisplay displayContents];
        native.displayString = @"native fixture";
        KeyboardGlowUIKitKGUPlainDisplay *clone = keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement fixture");
        keyboardglow_uikitCheck(clone && clone != native && [clone.displayString isEqual:@"replacement fixture"],@"fresh contents with requested title");
        keyboardglow_uikitCheck([native.displayString isEqual:@"native fixture"] &&
              !native.displayStringImage && !native.secondaryDisplayStrings && !native.secondaryDisplayStringImages &&
              !native.variantDisplayContents && !native.highlightedVariantsList && !native.fallbackContents &&
              !native.bundlePathOverride && native.displayPathType == 0 && !native.forceImageKeycap &&
              !native.stringKeycapOverImage && !native.fillPath && !native.force1xImages &&
              !native.flipImageHorizontally,@"native contents untouched and plain");
    });
    keyboardglow_uikitCase(@"plain-display-complex-content-rejected", ^{
        KeyboardGlowUIKitKGUPlainDisplay *complexFallback=[KeyboardGlowUIKitKGUPlainDisplay new];
        complexFallback.displayString=@"alternate glyph";
        NSDictionary *values = @{
            @"displayStringImage": @"image fixture",
            @"secondaryDisplayStrings": @[@"secondary fixture"],
            @"secondaryDisplayStringImages": @[@"secondary image fixture"],
            @"variantDisplayContents": @[@"variant fixture"],
            @"highlightedVariantsList": @[@"highlighted fixture"],
            @"fallbackContents": complexFallback,
            @"bundlePathOverride": @"bundle fixture"
        };
        for (NSString *name in values) {
            KeyboardGlowUIKitKGUPlainDisplay *native = [KeyboardGlowUIKitKGUPlainDisplay new];
            native.displayString = @"native fixture";
            [native setValue:values[name] forKey:name];
            keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),
                  [@"complex rejected: " stringByAppendingString:name]);
            keyboardglow_uikitCheck([native.displayString isEqual:@"native fixture"],@"rejection leaves native unchanged");
        }
        for (NSString *name in @[@"forceImageKeycap",@"stringKeycapOverImage",@"fillPath",@"force1xImages",@"flipImageHorizontally"]) {
            KeyboardGlowUIKitKGUPlainDisplay *native = [KeyboardGlowUIKitKGUPlainDisplay new];
            native.displayString = @"native fixture";
            [native setValue:@1 forKey:name];
            keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),
                  [@"true flag rejected: " stringByAppendingString:name]);
        }
        KeyboardGlowUIKitKGUPlainDisplay *path = [KeyboardGlowUIKitKGUPlainDisplay new];
        path.displayString = @"native fixture"; path.displayPathType = 1;
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(path,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),@"nonzero displayPathType rejected");
    });
    keyboardglow_uikitCase(@"plain-display-empty-arrays-and-default-fallback-accepted", ^{
        for (NSString *name in @[@"secondaryDisplayStrings",@"secondaryDisplayStringImages",@"variantDisplayContents",@"highlightedVariantsList"]) {
            KeyboardGlowUIKitKGUPlainDisplay *native = [KeyboardGlowUIKitKGUPlainDisplay new];
            native.displayString = @"native fixture";
            [native setValue:@[] forKey:name];
            native.fallbackContents=[KeyboardGlowUIKitKGUPlainDisplay new];
            keyboardglow_uikitCheck(keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement")!=nil,
                  [@"empty array and empty default fallback accepted: " stringByAppendingString:name]);
        }
    });
    keyboardglow_uikitCase(@"plain-display-cyclic-and-nested-fallback-rejected", ^{
        KeyboardGlowUIKitKGUPlainDisplay *native=[KeyboardGlowUIKitKGUPlainDisplay new]; native.displayString=@"native fixture";
        native.fallbackContents=native;
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),@"cycle rejected without recursion");
        native.fallbackContents=[KeyboardGlowUIKitKGUPlainDisplay new];
        native.fallbackContents.fallbackContents=[KeyboardGlowUIKitKGUPlainDisplay new];
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),@"nested fallback rejected");
        native.fallbackContents=nil;
    });
    keyboardglow_uikitCase(@"plain-display-empty-string-rejected", ^{
        KeyboardGlowUIKitKGUPlainDisplay *native = [KeyboardGlowUIKitKGUPlainDisplay new]; native.displayString = @"";
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@"replacement"),@"empty native display refused");
        native.displayString = @"native fixture";
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,KeyboardGlowUIKitKGUPlainDisplay.class,@""),@"empty replacement refused");
    });
    keyboardglow_uikitCase(@"plain-display-wrong-instance-getter-abi-rejected", ^{
        Class bad = objc_allocateClassPair(KeyboardGlowUIKitKGUPlainDisplay.class,"KeyboardGlowUIKitKGUWrongGetterABI",0);
        IMP implementation = imp_implementationWithBlock(^double(id receiver) { (void)receiver; return 3.5; });
        class_addMethod(bad,@selector(displayString),implementation,"d@:");
        objc_registerClassPair(bad);
        KeyboardGlowUIKitKGUPlainDisplay *native = [bad new]; native.displayString = @"native fixture";
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,bad,@"replacement"),@"reject double-returning displayString before typed dispatch");
    });
    keyboardglow_uikitCase(@"plain-display-wrong-class-method-abi-rejected", ^{
        Class bad = objc_allocateClassPair(KeyboardGlowUIKitKGUPlainDisplay.class,"KeyboardGlowUIKitKGUWrongDisplayABI",0);
        IMP implementation = imp_implementationWithBlock(^NSInteger(id receiver) { (void)receiver; return 7; });
        class_addMethod(object_getClass(bad),@selector(displayContents),implementation,"q@:");
        objc_registerClassPair(bad);
        KeyboardGlowUIKitKGUPlainDisplay *native = [bad new]; native.displayString = @"native fixture";
        keyboardglow_uikitCheck(!keyboardglow_copyPlainDisplayContents(native,bad,@"replacement"),@"must reject integer-returning +displayContents without calling it");
    });
}
