#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@interface CinemaWindow : NSWindowController <NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, NSMenuItemValidation>
- (instancetype)initWithHomeURL:(NSURL *)homeURL configuration:(WKWebViewConfiguration *)configuration;
- (void)goHome:(id)sender;
@end

@interface CinemaWindow ()
@property (nonatomic) NSURL *homeURL;
@property (nonatomic) WKWebView *webView;
@property (nonatomic) NSProgressIndicator *loadingIndicator;
@property (nonatomic) WKNavigation *activeNavigation;
@property (nonatomic) NSURL *failedURL;
@property (nonatomic) NSMutableSet<CinemaWindow *> *popups;
@property (nonatomic, weak) CinemaWindow *opener;
@end

static BOOL isHTTPSURL(NSURL *url) {
    return [url.scheme.lowercaseString isEqualToString:@"https"] && url.host.length &&
        url.user == nil && url.password == nil;
}

static BOOL isKinopoiskURL(NSURL *url) {
    if (!isHTTPSURL(url) || (url.port && url.port.integerValue != 443)) {
        return NO;
    }
    NSString *host = url.host.lowercaseString;
    return [host isEqualToString:@"hd.kinopoisk.ru"] ||
        [host isEqualToString:@"www.kinopoisk.ru"] || [host isEqualToString:@"kinopoisk.ru"];
}

static NSURL *kinopoiskURLFromText(NSString *text) {
    NSString *address = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!address.length || [address rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) {
        return nil;
    }
    if (![address containsString:@"://"]) {
        address = [@"https://" stringByAppendingString:address];
    }
    NSURL *url = [NSURL URLWithString:address];
    return isKinopoiskURL(url) ? url : nil;
}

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

    NSView *content = [[NSView alloc] initWithFrame:window.contentView.bounds];
    _webView.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_webView];

    _loadingIndicator = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
    _loadingIndicator.style = NSProgressIndicatorStyleSpinning;
    _loadingIndicator.controlSize = NSControlSizeSmall;
    _loadingIndicator.displayedWhenStopped = NO;
    _loadingIndicator.translatesAutoresizingMaskIntoConstraints = NO;
    [_loadingIndicator setAccessibilityLabel:@"Загрузка страницы"];
    [content addSubview:_loadingIndicator];
    [NSLayoutConstraint activateConstraints:@[
        [_webView.topAnchor constraintEqualToAnchor:content.topAnchor],
        [_webView.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [_webView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [_webView.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [_loadingIndicator.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [_loadingIndicator.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
    ]];

    window.title = @"Кинопоиск";
    window.contentMinSize = NSMakeSize(600, 400);
    window.contentView = content;
    window.initialFirstResponder = _webView;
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
    NSURL *failedURL = self.failedURL;
    if (failedURL) {
        [self.webView loadRequest:[NSURLRequest requestWithURL:failedURL]];
    } else if (self.webView.URL) {
        [self.webView reload];
    } else {
        [self goHome:sender];
    }
}

- (void)openLink:(id)sender {
    [self promptForLink:@"" invalid:NO];
}

- (void)promptForLink:(NSString *)value invalid:(BOOL)invalid {
    if (self.window.attachedSheet) {
        return;
    }
    NSAlert *prompt = [[NSAlert alloc] init];
    prompt.messageText = @"Открыть ссылку";
    prompt.informativeText = invalid ? @"Введите HTTPS-ссылку на Кинопоиск." :
        @"Вставьте ссылку на фильм, сериал или страницу Кинопоиска.";
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 360, 24)];
    field.placeholderString = @"https://hd.kinopoisk.ru/…";
    field.stringValue = value;
    [field setAccessibilityLabel:@"Ссылка на Кинопоиск"];
    prompt.accessoryView = field;
    [prompt addButtonWithTitle:@"Открыть"];
    [prompt addButtonWithTitle:@"Отмена"];
    prompt.window.initialFirstResponder = field;
    [prompt beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertFirstButtonReturn) {
            return;
        }
        NSURL *url = kinopoiskURLFromText(field.stringValue);
        if (url) {
            [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
        } else {
            // Let AppKit finish dismissing this sheet before presenting another one.
            dispatch_async(dispatch_get_main_queue(), ^{
                [self promptForLink:field.stringValue invalid:YES];
            });
        }
    }];
}

- (void)copyLink:(id)sender {
    NSURL *url = self.webView.URL;
    if (!isKinopoiskURL(url) || self.activeNavigation) {
        return;
    }
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    [pasteboard clearContents];
    [pasteboard setString:url.absoluteString forType:NSPasteboardTypeString];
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
        return self.failedURL != nil || self.webView.URL != nil || self.homeURL != nil;
    }
    if (action == @selector(copyLink:)) {
        return !self.activeNavigation && isKinopoiskURL(self.webView.URL);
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

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    self.activeNavigation = navigation;
    self.failedURL = nil;
    [self.loadingIndicator startAnimation:nil];
}

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation {
    self.window.subtitle = webView.URL.host ?: @"";
}

- (BOOL)finishNavigation:(WKNavigation *)navigation {
    if (navigation != self.activeNavigation) {
        return NO;
    }
    self.activeNavigation = nil;
    [self.loadingIndicator stopAnimation:nil];
    return YES;
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self finishNavigation:navigation];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
      withError:(NSError *)error {
    [self handleNavigationFailure:navigation error:error];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self handleNavigationFailure:navigation error:error];
}

- (void)handleNavigationFailure:(WKNavigation *)navigation error:(NSError *)error {
    // WebKit can cancel a provisional load when a link opens a separate window.
    if (![self finishNavigation:navigation] || ![error.domain isEqualToString:NSURLErrorDomain] ||
        error.code == NSURLErrorCancelled) {
        return;
    }
    NSURL *url = error.userInfo[NSURLErrorFailingURLErrorKey];
    self.failedURL = isHTTPSURL(url) ? url : self.webView.URL;
    NSString *message = error.localizedDescription;
    if (error.code == NSURLErrorNetworkConnectionLost || error.code == NSURLErrorNotConnectedToInternet) {
        message = @"Проверьте подключение к интернету и попробуйте открыть страницу снова.";
    }
    [self showLoadError:message];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self finishNavigation:self.activeNavigation];
    self.failedURL = webView.URL;
    [self showLoadError:@"Встроенный веб-процесс завершился."];
}

- (void)showLoadError:(NSString *)message {
    if (self.window.attachedSheet) {
        return;
    }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Не удалось загрузить страницу";
    alert.informativeText = message;
    [alert addButtonWithTitle:@"Повторить"];
    [alert addButtonWithTitle:@"Отмена"];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) {
            [self reloadPage:nil];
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
    [navigation addItem:NSMenuItem.separatorItem];
    [navigation addItemWithTitle:@"Открыть ссылку…" action:@selector(openLink:) keyEquivalent:@"o"];
    [navigation addItemWithTitle:@"Скопировать ссылку" action:@selector(copyLink:) keyEquivalent:@"L"];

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
