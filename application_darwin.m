#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@interface CinemaWindow : NSWindowController <NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, NSMenuItemValidation>
- (instancetype)initWithHomeURL:(NSURL *)homeURL configuration:(WKWebViewConfiguration *)configuration;
- (void)goHome:(id)sender;
@end

@interface CinemaWindow ()
@property (nonatomic) NSURL *homeURL;
@property (nonatomic) WKWebView *webView;
@property (nonatomic) NSMutableSet<CinemaWindow *> *popups;
@property (nonatomic, weak) CinemaWindow *opener;
@end

@implementation CinemaWindow

- (instancetype)initWithHomeURL:(NSURL *)homeURL configuration:(WKWebViewConfiguration *)configuration {
    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 1160, 760)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) {
        return nil;
    }

    _homeURL = homeURL;
    _popups = [NSMutableSet set];
    _webView = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:configuration];
    _webView.navigationDelegate = self;
    _webView.UIDelegate = self;
    _webView.allowsBackForwardNavigationGestures = YES;

    window.title = @"Кинопоиск";
    window.contentMinSize = NSMakeSize(600, 400);
    window.contentView = _webView;
    window.delegate = self;
    window.releasedWhenClosed = NO;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    [window center];
    if (homeURL) {
        [window setFrameAutosaveName:@"CinemaWindow"];
    }
    return self;
}

- (void)goHome:(id)sender {
    if (self.homeURL) {
        [self.webView loadRequest:[NSURLRequest requestWithURL:self.homeURL]];
    }
}

- (void)goBack:(id)sender {
    [self.webView goBack];
}

- (void)goForward:(id)sender {
    [self.webView goForward];
}

- (void)reloadPage:(id)sender {
    if (self.webView.URL) {
        [self.webView reload];
    } else {
        [self goHome:sender];
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = item.action;
    if (action == @selector(goBack:)) {
        return self.webView.canGoBack;
    }
    if (action == @selector(goForward:)) {
        return self.webView.canGoForward;
    }
    if (action == @selector(goHome:)) {
        return self.homeURL != nil;
    }
    if (action == @selector(reloadPage:)) {
        return self.webView.URL != nil || self.homeURL != nil;
    }
    return YES;
}

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = action.request.URL;
    BOOL allowed = [url.scheme.lowercaseString isEqualToString:@"https"] ||
        [url.absoluteString isEqualToString:@"about:blank"];
    // Subframes keep WebKit's default policies for web content and embedded media.
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        allowed = YES;
    }
    decisionHandler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (WKWebView *)webView:(WKWebView *)webView
createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
  forNavigationAction:(WKNavigationAction *)action
       windowFeatures:(WKWindowFeatures *)features {
    CinemaWindow *popup = [[CinemaWindow alloc] initWithHomeURL:nil configuration:configuration];
    popup.opener = self;
    [self.popups addObject:popup];
    [popup.window setContentSize:NSMakeSize(780, 610)];
    [popup.window center];
    [popup showWindow:nil];
    return popup.webView;
}

- (void)webViewDidClose:(WKWebView *)webView {
    [self.window close];
}

- (void)windowWillClose:(NSNotification *)notification {
    for (CinemaWindow *popup in self.popups.allObjects) {
        [popup.window close];
    }
    [self.opener.popups removeObject:self];
}

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation {
    self.window.subtitle = webView.URL.host ?: @"";
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
      withError:(NSError *)error {
    // WebKit can cancel a provisional load when a link opens a separate window.
    if (![error.domain isEqualToString:NSURLErrorDomain] || error.code == NSURLErrorCancelled) {
        return;
    }
    [self showLoadError:error.localizedDescription
                 retry:error.userInfo[NSURLErrorFailingURLErrorKey]];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self showLoadError:@"Встроенный веб-процесс завершился." retry:webView.URL];
}

- (void)showLoadError:(NSString *)message retry:(NSURL *)url {
    if (self.window.attachedSheet) {
        return;
    }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Не удалось загрузить страницу";
    alert.informativeText = message;
    [alert addButtonWithTitle:@"Повторить"];
    [alert addButtonWithTitle:@"Закрыть"];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) {
            if (url) {
                [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
            } else {
                [self reloadPage:nil];
            }
        }
    }];
}

@end

@interface CinemaApplication : NSObject <NSApplicationDelegate>
@property (nonatomic) NSURL *homeURL;
@property (nonatomic) CinemaWindow *cinema;
@end

static NSMenu *addMenu(NSMenu *bar, NSString *title) {
    NSMenuItem *root = [[NSMenuItem alloc] init];
    [bar addItem:root];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    root.submenu = menu;
    return menu;
}

static void installMenu(void) {
    NSMenu *bar = [[NSMenu alloc] init];
    NSApp.mainMenu = bar;

    NSMenu *app = addMenu(bar, @"Кинопоиск");
    [app addItemWithTitle:@"О программе" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app addItem:NSMenuItem.separatorItem];
    [app addItemWithTitle:@"Скрыть Кинопоиск" action:@selector(hide:) keyEquivalent:@"h"];
    [app addItemWithTitle:@"Завершить Кинопоиск" action:@selector(terminate:) keyEquivalent:@"q"];

    NSMenu *edit = addMenu(bar, @"Правка");
    [edit addItemWithTitle:@"Отменить" action:@selector(undo:) keyEquivalent:@"z"];
    [edit addItemWithTitle:@"Повторить" action:@selector(redo:) keyEquivalent:@"Z"];
    [edit addItem:NSMenuItem.separatorItem];
    [edit addItemWithTitle:@"Вырезать" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Копировать" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Вставить" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Выделить всё" action:@selector(selectAll:) keyEquivalent:@"a"];

    NSMenu *navigation = addMenu(bar, @"Навигация");
    [navigation addItemWithTitle:@"Назад" action:@selector(goBack:) keyEquivalent:@"["];
    [navigation addItemWithTitle:@"Вперёд" action:@selector(goForward:) keyEquivalent:@"]"];
    [navigation addItemWithTitle:@"Главная" action:@selector(goHome:) keyEquivalent:@"H"];
    [navigation addItemWithTitle:@"Обновить" action:@selector(reloadPage:) keyEquivalent:@"r"];

    NSMenu *windows = addMenu(bar, @"Окно");
    [windows addItemWithTitle:@"Закрыть окно" action:@selector(performClose:) keyEquivalent:@"w"];
    NSMenuItem *fullScreen = [windows addItemWithTitle:@"Полноэкранный режим"
        action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
    fullScreen.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
    NSApp.windowsMenu = windows;
}

@implementation CinemaApplication

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    installMenu();

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    configuration.preferences.elementFullscreenEnabled = YES;
    // The site starts playback asynchronously after its own play button is clicked.
    configuration.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    // Let sites recognize the installed desktop WebKit when selecting a player.
    NSURL *safariURL = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.Safari"];
    NSBundle *safari = safariURL ? [NSBundle bundleWithURL:safariURL] : nil;
    NSString *version = [safari objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (version.length) {
        configuration.applicationNameForUserAgent = [NSString stringWithFormat:
            @"Version/%@ Safari/605.1.15", version];
    }

    self.cinema = [[CinemaWindow alloc] initWithHomeURL:self.homeURL configuration:configuration];
    [self.cinema showWindow:nil];
    [self.cinema goHome:nil];
    [NSApp activate];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)application {
    return YES;
}

@end

void runApplication(const char *startURL) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) CinemaApplication *delegate = [[CinemaApplication alloc] init];
        delegate.homeURL = [NSURL URLWithString:[NSString stringWithUTF8String:startURL]];
        NSApp.delegate = delegate;
        [NSApp run];
    }
}
