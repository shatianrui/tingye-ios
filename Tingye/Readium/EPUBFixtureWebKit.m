#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

// Called from EPUBNavigatorHost before the fixture creates an EPUB navigator.
void EPUBFixtureWebKitInstall(void);

#if DEBUG && TARGET_OS_SIMULATOR

// WebKit 313882: iOS 26.4 asks AppSSO whether a custom-scheme navigation can be
// taken over before it will deliver the request to the registered WKURLSchemeHandler.
// That query blocks the first EPUB chapter in a simulator session for about twenty
// seconds (and indefinitely without network). Turning the preference off via KVC
// did not stop canPerformAuthorizationWithURL from running, so the first UI test
// still timed out while later EPUB tests reused the cached "not registered" answer.
// Skip the query for every non-http(s) URL, and also set the preference directly.

static BOOL TingyeShouldSkipAppSSO(NSURL *url) {
    NSString *scheme = url.scheme.lowercaseString;
    if (scheme.length == 0) return YES;
    return ![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"];
}

static void TingyeConfigureOfflineNavigation(WKWebViewConfiguration *config, NSString *scheme) {
    WKPreferences *preferences = config.preferences;
    if ([scheme.lowercaseString isEqualToString:@"readium"]) {
        // On iOS 26.4 the response policy can wait for Safe Browsing even after
        // the local EPUB scheme handler has supplied the chapter bytes.
        preferences.fraudulentWebsiteWarningEnabled = NO;
    }
    SEL setter = NSSelectorFromString(@"_setExtensibleSSOEnabled:");
    NSMethodSignature *signature = [preferences methodSignatureForSelector:setter];
    if (signature) {
        NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
        invocation.selector = setter;
        BOOL enabled = NO;
        [invocation setArgument:&enabled atIndex:2];
        [invocation invokeWithTarget:preferences];
    }
    // Write back in case the getter handed out a copy.
    config.preferences = preferences;
}

static IMP tingyeOriginalRegister = NULL;
static IMP tingyeOriginalCanPerform = NULL;
static IMP tingyeOriginalSync = NULL;
static IMP tingyeOriginalSyncInternal = NULL;
static void TingyeInstallAppSSOBypass(void);

static void TingyeRegisterScheme(id self, SEL _cmd, id handler, NSString *scheme) {
    TingyeInstallAppSSOBypass();
    ((void (*)(id, SEL, id, NSString *))tingyeOriginalRegister)(self, _cmd, handler, scheme);
    if (handler) TingyeConfigureOfflineNavigation((WKWebViewConfiguration *)self, scheme);
}

typedef void (^TingyeSOCompletion)(BOOL);
static void TingyeCanPerform(id self, SEL _cmd, NSURL *url, NSInteger responseCode, NSString *caller, BOOL useInternal, TingyeSOCompletion completion) {
    if (TingyeShouldSkipAppSSO(url) || !tingyeOriginalCanPerform) {
        if (completion) completion(NO);
        return;
    }
    ((void (*)(id, SEL, NSURL *, NSInteger, NSString *, BOOL, TingyeSOCompletion))tingyeOriginalCanPerform)(self, _cmd, url, responseCode, caller, useInternal, completion);
}

static BOOL TingyeSyncCanPerform(id self, SEL _cmd, NSURL *url, NSInteger responseCode) {
    if (TingyeShouldSkipAppSSO(url) || !tingyeOriginalSync) return NO;
    return ((BOOL (*)(id, SEL, NSURL *, NSInteger))tingyeOriginalSync)(self, _cmd, url, responseCode);
}

static BOOL TingyeSyncCanPerformInternal(id self, SEL _cmd, NSURL *url, NSInteger responseCode, BOOL useInternal) {
    if (TingyeShouldSkipAppSSO(url) || !tingyeOriginalSyncInternal) return NO;
    return ((BOOL (*)(id, SEL, NSURL *, NSInteger, BOOL))tingyeOriginalSyncInternal)(self, _cmd, url, responseCode, useInternal);
}

static void TingyeReplaceClassMethod(Class cls, SEL sel, IMP next, unsigned expectedArguments, IMP *original) {
    Method method = class_getClassMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != expectedArguments) return;
    *original = method_setImplementation(method, next);
}

static void TingyeInstallAppSSOBypass(void) {
    static BOOL installed = NO;
    if (installed) return;
    [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/AppSSO.framework"] load];
    Class cls = NSClassFromString(@"SOAuthorization");
    if (!cls) return;
    // self, _cmd, url, responseCode, caller, useInternal, completion
    TingyeReplaceClassMethod(cls, NSSelectorFromString(@"canPerformAuthorizationWithURL:responseCode:callerBundleIdentifier:useInternalExtensions:completion:"), (IMP)TingyeCanPerform, 7, &tingyeOriginalCanPerform);
    TingyeReplaceClassMethod(cls, NSSelectorFromString(@"canPerformAuthorizationWithURL:responseCode:"), (IMP)TingyeSyncCanPerform, 4, &tingyeOriginalSync);
    TingyeReplaceClassMethod(cls, NSSelectorFromString(@"canPerformAuthorizationWithURL:responseCode:useInternalExtensions:"), (IMP)TingyeSyncCanPerformInternal, 5, &tingyeOriginalSyncInternal);
    installed = tingyeOriginalCanPerform != NULL || tingyeOriginalSync != NULL || tingyeOriginalSyncInternal != NULL;
}

static void TingyeInstallSchemeHook(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method method = class_getInstanceMethod([WKWebViewConfiguration class], @selector(setURLSchemeHandler:forURLScheme:));
        if (!method || method_getNumberOfArguments(method) != 4) return;
        tingyeOriginalRegister = method_getImplementation(method);
        method_setImplementation(method, (IMP)TingyeRegisterScheme);
    });
}

void EPUBFixtureWebKitInstall(void) {
    TingyeInstallAppSSOBypass();
    TingyeInstallSchemeHook();
}

#else

void EPUBFixtureWebKitInstall(void) {}

#endif
