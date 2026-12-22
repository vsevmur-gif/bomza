#import <UIKit/UIKit.h>
#include "MiOSLab.h"
#include <LabSelectionFilter.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>

static const char *identity(void) { return NSBundle.mainBundle.bundleIdentifier.UTF8String; }
static UILabel *label(NSString *text, UIFontTextStyle style) {
    UILabel *v=[UILabel new]; v.text=text; v.numberOfLines=0;
    v.font=[UIFont preferredFontForTextStyle:style]; v.adjustsFontForContentSizeCategory=YES;
    return v;
}
@interface LabView : UIViewController <UITextFieldDelegate> {
    int _root;
#if defined(LAB_GROUP) && !LAB_SHARE
    int _lease;
#endif
    LabSelection _selection;
    UILabel *_status;
    UISegmentedControl *_profiles,*_color;
    UITextField *_note;
    UIButton *_save,*_reload,*_close;
}
@end
@implementation LabView
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    b.configuration=UIButtonConfiguration.tintedButtonConfiguration;
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    return b;
}
- (void)enableEditor:(BOOL)enabled {
    _note.enabled=_color.enabled=_save.enabled=_reload.enabled=_close.enabled=enabled;
    if (!enabled) {
        [_note.undoManager removeAllActions];
        [_note resignFirstResponder]; _note.text=@"";
        _save.tintColor=UIColor.systemBlueColor;
        [_note.undoManager removeAllActions];
        _color.selectedSegmentIndex=UISegmentedControlNoSegment;
        _profiles.selectedSegmentIndex=UISegmentedControlNoSegment;
    }
}
- (void)closeProfile {
    [self enableEditor:NO];
#if LAB_SHARE
    [_profiles setEnabled:NO forSegmentAtIndex:0];
    [_profiles setEnabled:NO forSegmentAtIndex:1];
    [self.extensionContext completeRequestReturningItems:@[] completionHandler:nil];
#else
    BOOL ok=LabClearSelection(_root,identity(),&_selection);
    _status.text=ok?@"Профиль закрыт. Выберите A или B.":@"Хранилище недоступно. Откройте приложение заново.";
    _profiles.enabled=ok;
#endif
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.systemBackgroundColor;
#ifdef LAB_GROUP
    NSURL *base=[NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:@LAB_GROUP];
    NSString *path=[base.path stringByAppendingPathComponent:@"MiOSLab"];
#else
    NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/MiOSLab"];
#endif
    _root=-1;
    if (path.length) {
        mkdir(path.fileSystemRepresentation,0700);
        _root=open(path.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    }
#if defined(LAB_GROUP) && !LAB_SHARE
    _lease=LabBeginHost(_root,identity());
    if (_lease<0 && _root>=0) { close(_root); _root=-1; }
#endif
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scroll];
    UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical;
    stack.spacing=14; stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide,*content=scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:26],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44]]];
    _profiles=[[UISegmentedControl alloc] initWithItems:@[@"Профиль A",@"Профиль B"]];
    _profiles.accessibilityIdentifier=@"lab.profiles";
    [_profiles addTarget:self action:@selector(selectProfile) forControlEvents:UIControlEventValueChanged];
    _note=[UITextField new]; _note.placeholder=@"Введите текст"; _note.borderStyle=UITextBorderStyleRoundedRect;
    _note.accessibilityIdentifier=@"lab.note"; _note.delegate=self; _note.returnKeyType=UIReturnKeyDone;
    _note.autocorrectionType=UITextAutocorrectionTypeNo;
    _color=[[UISegmentedControl alloc] initWithItems:@[@"Синий",@"Зелёный"]];
    _color.accessibilityIdentifier=@"lab.color";
    _status=label(@"",UIFontTextStyleBody); _status.accessibilityIdentifier=@"lab.status";
    _save=[self button:@"Сохранить" action:@selector(save)];
    _save.configuration=UIButtonConfiguration.filledButtonConfiguration;
    [_save setTitle:@"Сохранить" forState:UIControlStateNormal];
    _reload=[self button:@"Прочитать с диска" action:@selector(reloadData)];
    _close=[self button:@"Закрыть профиль" action:@selector(closeProfile)];
    UILabel *hint=label(@"Сохраните разные заметки в A и B. При смене профиля несохранённые правки сбрасываются.",UIFontTextStyleFootnote);
    hint.textColor=UIColor.secondaryLabelColor;
    for (UIView *v in @[label(@"miOS Lab",UIFontTextStyleLargeTitle),_profiles,_status,
                       label(@"Текст файла",UIFontTextStyleHeadline),_note,
                       label(@"Цвет кнопки",UIFontTextStyleHeadline),_color,_save,_reload,_close,hint])
        [stack addArrangedSubview:v];
#if LAB_SHARE
    [self enableEditor:NO];
    [_close setTitle:@"Готово" forState:UIControlStateNormal]; _close.enabled=YES;
    _status.text=@"Выберите профиль, открытый в miOS Lab. Переданный текст не читается.";
#else
    [self closeProfile];
#endif
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }
- (BOOL)stillSelected {
    LabSelection current;
    if (LabAttach(_root,identity(),_selection.bytes[0],&current) && !memcmp(&current,&_selection,sizeof(current))) return YES;
    memset(&_selection,0,sizeof(_selection)); [self enableEditor:NO];
#if LAB_SHARE
    _close.enabled=YES;
#endif
    _status.text=@"Выбор изменился. Выберите профиль заново."; return NO;
}
- (void)selectProfile {
    NSInteger index=_profiles.selectedSegmentIndex;
    [self enableEditor:NO];
    char profile=index==0?'A':index==1?'B':0;
#if LAB_SHARE
    _close.enabled=YES;
    if (!LabAttach(_root,identity(),profile,&_selection)) {
#else
    if (!LabSelect(_root,identity(),profile,true,&_selection)) {
#endif
        _status.text=@"Не удалось открыть профиль."; return;
    }
    _profiles.selectedSegmentIndex=index;
    [self reloadData];
}
- (void)reloadData {
    if (![self stillSelected]) return;
    char text[1024]; unsigned char color=0;
    ssize_t n=LabRead(_root,identity(),&_selection,LabFiles,"note",text,sizeof(text));
    BOOL hasColor=LabRead(_root,identity(),&_selection,LabSettings,"color",&color,1)==1 && color<2;
    if (![self stillSelected]) return;
    NSString *note=n>=0?[[NSString alloc] initWithBytes:text length:(NSUInteger)n encoding:NSUTF8StringEncoding]:nil;
    [_note.undoManager removeAllActions]; _note.text=note?:@"";
    _color.selectedSegmentIndex=hasColor?color:0;
    _save.tintColor=hasColor && color==1?UIColor.systemGreenColor:UIColor.systemBlueColor;
    [self enableEditor:YES];
    _status.text=note && hasColor?@"Файл и настройка прочитаны.":@"Нет полной записи. Можно сохранить новую.";
}
- (void)save {
    [_note resignFirstResponder];
    if (![self stillSelected]) return;
    NSData *value=[(_note.text?:@"") dataUsingEncoding:NSUTF8StringEncoding];
    if (!value.length || value.length>1024) { _status.text=@"Введите от 1 до 1024 байт UTF-8."; return; }
    unsigned char color=(unsigned char)_color.selectedSegmentIndex;
    if (color>1 || !LabWrite(_root,identity(),&_selection,LabFiles,"note",value.bytes,value.length) ||
        !LabWrite(_root,identity(),&_selection,LabSettings,"color",&color,1)) {
        if ([self stillSelected]) _status.text=@"Ошибка записи. Заново прочитайте оба значения.";
        return;
    }
    [self reloadData];
}
- (void)dealloc {
#if defined(LAB_GROUP) && !LAB_SHARE
    if (self.isViewLoaded && _lease>=0) close(_lease);
#endif
    if (self.isViewLoaded && _root>=0) close(_root);
}
@end
#if !LAB_SHARE
@interface LabApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation LabApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[LabView new]; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(LabApp.class)); }
}
#endif
