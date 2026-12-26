import Foundation
import SwiftUI
import UIKit
@preconcurrency import WebKit
import AudioToolbox
import UserNotifications
@preconcurrency import BackgroundTasks

// MARK: - Weak WKScriptMessageHandler Proxy
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Keep-Alive WebView Container UIViewController
final class KeepAliveContainerViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    func attachWebView(_ webView: WKWebView) {
        guard webView.superview !== view else { return }
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
}

// MARK: - SwiftUI Bridge for Zero-Reload WKWebView Stack
struct KeepAliveWebContainerView: UIViewControllerRepresentable {
    let controller: KeepAliveContainerViewController

    func makeUIViewController(context: Context) -> KeepAliveContainerViewController {
        controller
    }

    func updateUIViewController(_ uiViewController: KeepAliveContainerViewController, context: Context) {
        // Keep-alive state managed directly by WorkspaceEngine
    }
}

// MARK: - Supporting UI State Models
struct ToastBannerItem: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    let symbolName: String
    let tintColor: Color
}

struct PendingDownloadPrompt: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let filename: String
}

// MARK: - Workspace Engine (Core WebKit, Notifications, Multi-Account & Sync)
@MainActor
final class WorkspaceEngine: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let shared = WorkspaceEngine()
    static let bgRefreshIdentifier = "com.antigravity.mobile.refresh"

    let containerViewController = KeepAliveContainerViewController()

    @Published var selectedTab: AppTab = .workspace
    @Published var workspaces: [RemoteWorkspace] = []
    @Published var activeWorkspaceId: String = ""
    @Published var isFullscreen: Bool = false
    @Published var isPresentingQRScanner: Bool = false

    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var backHistoryItems: [WKBackForwardListItem] = []

    @Published var currentZoom: CGFloat = 1.0
    @Published var notificationsEnabled: Bool
    @Published var notificationAuthStatus: UNAuthorizationStatus = .authorized
    @Published var autoSyncEnabled: Bool
    @Published var tabBarAutoMinimize: Bool
    @Published var remoteUiEnabled: Bool

    @Published var isViewingConversation: Bool = false
    @Published var activeConversationTitle: String = ""
    @Published var isOnGoogleAuthPage: Bool = false
    @Published var remoteFeed: RemoteFeedSnapshot? = nil
    @Published var isRefreshingRemoteFeed: Bool = false

    @Published var activeToast: ToastBannerItem? = nil
    @Published var pendingDownloadPrompt: PendingDownloadPrompt? = nil
    @Published var startedDownloadFilename: String? = nil
    @Published var showAccessDeniedAlert: Bool = false
    @Published var showCacheClearedAlert: Bool = false

    private var webViews: [String: WKWebView] = [:]
    private weak var scriptHandlerProxy: WeakScriptMessageHandler?
    private var remoteRefreshTimeoutTask: Task<Void, Never>?

    // Background Keep-Alive & Auto-Sync
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var bgPollTask: Task<Void, Never>?
    private var lastBackgroundDate = Date()
    private var busyWorkspaceIds: Set<String> = []

    // Notification Anti-False-Positive Guard & Cooldown
    private var suppressNotificationUntil = Date().addingTimeInterval(6.5)
    private var lastNotificationFiredAt = Date.distantPast
    private var toastHideTask: Task<Void, Never>?

    // Multi-Account Google Session State Tracking
    private var isProgrammaticAccountNavigation: Set<String> = []
    private var pendingAccountSwitchTimestamps: [String: Date] = [:]
    private var hasCompletedInitialAccountCheck: Set<String> = []
    private var hasAttemptedAccountMismatchRecovery: Set<String> = []

    private let keyNotificationsEnabled = "ag_notifications_enabled"
    private let keyAutoSyncEnabled = "ag_autosync_enabled"
    private let keyTabBarAutoMinimize = "ag_tabbar_autominimize"
    private let keyRemoteUiEnabled = "ag_remote_ui_enabled"
    private let keyPageZoom = "ag_page_zoom"

    var remoteHostDisplayName: String {
        if let host = remoteFeed?.hostName.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty {
            return host
        }
        return activeWorkspace?.name ?? "Antigravity"
    }

    var shouldShowRemoteHome: Bool {
        remoteUiEnabled && !isViewingConversation && !isOnGoogleAuthPage && !isFullscreen
    }

    var activeWorkspace: RemoteWorkspace? {
        workspaces.first { $0.id == activeWorkspaceId }
    }

    var activeLiveWebUrl: URL? {
        webViews[activeWorkspaceId]?.url
    }

    var activeAccountDisplay: String {
        guard let ws = activeWorkspace else { return "Tự động theo phiên Web" }
        if let email = ws.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            if let idx = ws.sessionIndex, !idx.isEmpty, idx != "0" {
                return "\(email) (/u/\(idx)/)"
            }
            return email
        }
        if let idx = ws.sessionIndex, !idx.isEmpty, idx != "0" {
            return "Phiên Google (/u/\(idx)/)"
        }
        return "Tự động theo phiên Google"
    }

    private override init() {
        self.notificationsEnabled = UserDefaults.standard.object(forKey: "ag_notifications_enabled") as? Bool ?? true
        self.autoSyncEnabled = UserDefaults.standard.object(forKey: "ag_autosync_enabled") as? Bool ?? true
        self.tabBarAutoMinimize = UserDefaults.standard.object(forKey: "ag_tabbar_autominimize") as? Bool ?? true
        self.remoteUiEnabled = UserDefaults.standard.object(forKey: "ag_remote_ui_enabled") as? Bool ?? true

        let savedZoom = UserDefaults.standard.double(forKey: "ag_page_zoom")
        if savedZoom >= 0.7 && savedZoom <= 2.5 {
            self.currentZoom = CGFloat(savedZoom)
        }

        super.init()
        loadWorkspaces()
        refreshNotificationAuthStatus()
    }

    func refreshNotificationAuthStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            Task { @MainActor [weak self] in
                self?.notificationAuthStatus = status
            }
        }
    }

    // MARK: - Settings Persistence Bindings
    func setNotificationsEnabled(_ enabled: Bool) {
        notificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: keyNotificationsEnabled)
    }

    func setAutoSyncEnabled(_ enabled: Bool) {
        autoSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: keyAutoSyncEnabled)
    }

    func setTabBarAutoMinimize(_ enabled: Bool) {
        tabBarAutoMinimize = enabled
        UserDefaults.standard.set(enabled, forKey: keyTabBarAutoMinimize)
    }

    func setRemoteUiEnabled(_ enabled: Bool) {
        remoteUiEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: keyRemoteUiEnabled)
        let enabledStr = enabled ? "true" : "false"
        for (_, wv) in webViews {
            wv.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'setRemoteMode', enabled:\(enabledStr)});", completionHandler: nil)
        }
        if !enabled {
            isViewingConversation = false
            activeConversationTitle = ""
        } else {
            refreshRemoteFeed(clickWebRefresh: false)
        }
    }

    // MARK: - Workspaces Lifecycle & Zero-Reload Keep-Alive
    func loadWorkspaces() {
        workspaces = WorkspaceStore.shared.getWorkspaces()
        activeWorkspaceId = WorkspaceStore.shared.getActiveWorkspaceId()

        if !workspaces.contains(where: { $0.id == activeWorkspaceId }), let first = workspaces.first {
            activeWorkspaceId = first.id
            WorkspaceStore.shared.setActiveWorkspaceId(first.id)
        }

        for ws in workspaces {
            _ = ensureWebView(for: ws)
        }

        updateActiveVisibility()
        syncNavigationState()
    }

    @discardableResult
    private func ensureWebView(for ws: RemoteWorkspace) -> WKWebView {
        if let existing = webViews[ws.id] {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = WKWebsiteDataStore.default()

        let proxy = WeakScriptMessageHandler(delegate: self)
        self.scriptHandlerProxy = proxy
        config.userContentController.add(proxy, name: "antigravityNative")
        config.userContentController.add(proxy, name: "antigravityUsage")

        let earlyNotificationScriptSource = """
        (function() {
            const host = (window.location.hostname || '').toLowerCase();
            const isTopFrame = (window === window.top);
            if (!isTopFrame && (host.indexOf('ogs.google.') !== -1 || host.indexOf('accounts.google.') !== -1 || host.indexOf('gstatic.') !== -1)) {
                return;
            }
            if (window.__agEarlyNotificationHooked) return;
            window.__agEarlyNotificationHooked = true;

            function postWebNotif(title, body, tag) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityNative) {
                        window.webkit.messageHandlers.antigravityNative.postMessage({
                            action: 'webNotification',
                            title: String(title || ''),
                            body: String(body || ''),
                            tag: String(tag || '')
                        });
                    }
                } catch(e) {}
            }

            try {
                const OrigNotification = window.Notification;
                function BridgedNotification(title, options) {
                    const opts = options && typeof options === 'object' ? options : {};
                    postWebNotif(title, opts.body || '', opts.tag || '');
                    this.title = String(title || '');
                    this.body = String(opts.body || '');
                    this.tag = String(opts.tag || '');
                    this.close = function() {};
                    this.addEventListener = function() {};
                    this.removeEventListener = function() {};
                    if (OrigNotification && typeof OrigNotification === 'function') {
                        try { return new OrigNotification(title, options); } catch(e) {}
                    }
                }
                BridgedNotification.permission = 'granted';
                BridgedNotification.maxActions = 2;
                BridgedNotification.requestPermission = function(cb) {
                    if (typeof cb === 'function') {
                        try { cb('granted'); } catch(e) {}
                    }
                    return Promise.resolve('granted');
                };
                window.Notification = BridgedNotification;
            } catch(e) {}

            try {
                if (typeof ServiceWorkerRegistration !== 'undefined' && ServiceWorkerRegistration.prototype && ServiceWorkerRegistration.prototype.showNotification) {
                    const origShow = ServiceWorkerRegistration.prototype.showNotification;
                    ServiceWorkerRegistration.prototype.showNotification = function(title, options) {
                        const opts = options && typeof options === 'object' ? options : {};
                        postWebNotif(title, opts.body || '', opts.tag || '');
                        try { return origShow.apply(this, arguments); } catch(e) { return Promise.resolve(); }
                    };
                }
            } catch(e) {}
        })();
        """
        let earlyNotificationScript = WKUserScript(source: earlyNotificationScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(earlyNotificationScript)

        let watcherScriptSource = """
        (function() {
            const host = (window.location.hostname || '').toLowerCase();
            const isTopFrame = (window === window.top);
            if (!isTopFrame && (host.indexOf('ogs.google.') !== -1 || host.indexOf('accounts.google.') !== -1 || host.indexOf('gstatic.') !== -1)) {
                return;
            }
            if (window.__agCompletionWatcherActive) return;
            window.__agCompletionWatcherActive = true;

            const SETTLE_INITIAL_MS = 4500;
            const SETTLE_ROUTE_MS = 3000;
            const MIN_BUSY_MS = 1800;
            const IDLE_CONFIRM_MS = 1800;
            const MUTATION_QUIET_MS = 1600;
            const NOTIFY_COOLDOWN_MS = 7000;

            let settleUntil = Date.now() + SETTLE_INITIAL_MS;
            let isBusy = false;
            let hadExplicitBusyUI = false;
            let busyStartTime = 0;
            let busyUrl = location.href;
            let busyStartTextLen = 0;
            let idleSince = 0;
            let lastHref = location.href;
            let lastNotifiedAt = 0;
            let userSentAt = 0;
            let lastContentMutationAt = 0;
            let addedCharsSinceUserSend = 0;
            let lastTitle = '';

            function postNative(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityNative) {
                        window.webkit.messageHandlers.antigravityNative.postMessage(payload);
                    }
                } catch(e) {}
            }

            function collectDeep(root, selector) {
                const results = [];
                const stack = [root || document];
                while (stack.length > 0) {
                    const cur = stack.pop();
                    if (!cur) continue;
                    if (cur.querySelectorAll) {
                        try {
                            const matched = cur.querySelectorAll(selector);
                            for (let i = 0; i < matched.length; i++) results.push(matched[i]);
                        } catch(e) {}
                        const all = cur.querySelectorAll('*');
                        for (let i = 0; i < all.length; i++) {
                            if (all[i].shadowRoot) stack.push(all[i].shadowRoot);
                        }
                    }
                }
                return results;
            }

            function resetState(reason, extraSettleMs) {
                if (isBusy) {
                    postNative({ action: 'conversationBusyChanged', busy: false });
                }
                isBusy = false;
                hadExplicitBusyUI = false;
                busyStartTime = 0;
                idleSince = 0;
                addedCharsSinceUserSend = 0;
                const ms = typeof extraSettleMs === 'number' ? extraSettleMs : SETTLE_ROUTE_MS;
                settleUntil = Math.max(settleUntil, Date.now() + ms);
            }

            window.__agResetWatcher = function(reason) {
                resetState(reason || 'native', SETTLE_INITIAL_MS);
            };

            function onRouteChange() {
                if (location.href !== lastHref) {
                    lastHref = location.href;
                    resetState('route', SETTLE_ROUTE_MS);
                    if (isTopFrame) {
                        postNative({ action: 'navigationStateChanged' });
                    }
                }
            }

            try {
                const origPushState = history.pushState;
                history.pushState = function() {
                    const ret = origPushState.apply(this, arguments);
                    onRouteChange();
                    return ret;
                };
                const origReplaceState = history.replaceState;
                history.replaceState = function() {
                    const ret = origReplaceState.apply(this, arguments);
                    onRouteChange();
                    return ret;
                };
                window.addEventListener('popstate', onRouteChange);
            } catch(e) {}

            function markUserSent() {
                userSentAt = Date.now();
                addedCharsSinceUserSend = 0;
                lastContentMutationAt = 0;
            }

            function isStopButtonElement(btn) {
                if (!btn) return false;
                const aria = (btn.getAttribute('aria-label') || '').trim();
                const title = (btn.getAttribute('title') || '').trim();
                const testId = (btn.getAttribute('data-testid') || '').trim();
                const combined = aria + ' ' + title + ' ' + testId;
                if (/\\b(stop|cancel|abort|interrupt|dừng)\\b/i.test(combined) && !/\\b(close|dismiss|dialog|modal|audio|video|record|mic|voice)\\b/i.test(combined)) {
                    return true;
                }
                const vh = window.innerHeight || 800;
                const rect = btn.getBoundingClientRect();
                if (rect.top >= vh - 240 && rect.width >= 18 && rect.width <= 60 && rect.height >= 18 && rect.height <= 60) {
                    const svg = btn.querySelector('svg');
                    if (svg && svg.querySelector('rect') && !svg.querySelector('path')) {
                        return true;
                    }
                }
                return false;
            }

            document.addEventListener('keydown', function(e) {
                if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) {
                    const target = e.target;
                    if (target && (target.tagName === 'TEXTAREA' || target.isContentEditable)) {
                        const txt = (target.value || target.innerText || '').trim();
                        if (txt.length > 0) {
                            markUserSent();
                        }
                    }
                }
            }, true);

            document.addEventListener('click', function(e) {
                const btn = e.target && e.target.closest ? e.target.closest('button, [role="button"]') : null;
                if (!btn) return;
                if (isStopButtonElement(btn)) {
                    resetState('user-stopped', 2500);
                    return;
                }
                const label = ((btn.getAttribute('aria-label') || '') + ' ' + (btn.getAttribute('title') || '')).toLowerCase();
                const rect = btn.getBoundingClientRect();
                const isNearBottomComposer = rect.bottom >= (window.innerHeight || 800) - 260;
                if (/\\b(send|submit|gửi)\\b/i.test(label) || (btn.type === 'submit' && isNearBottomComposer)) {
                    markUserSent();
                }
            }, true);

            function isElementVisible(el) {
                if (!el || !el.isConnected) return false;
                const rect = el.getBoundingClientRect();
                if (rect.width <= 0 || rect.height <= 0) return false;
                const style = window.getComputedStyle(el);
                return style.display !== 'none' && style.visibility !== 'hidden' && parseFloat(style.opacity || '1') > 0.05;
            }

            function detectProjectName() {
                try {
                    const selectors = [
                        '[data-project-name]',
                        '[data-project]',
                        '.project-name'
                    ];
                    for (let i = 0; i < selectors.length; i++) {
                        const els = collectDeep(document, selectors[i]);
                        for (let j = 0; j < els.length; j++) {
                            const el = els[j];
                            if (el && isElementVisible(el)) {
                                const txt = (el.getAttribute('data-project-name') || el.getAttribute('data-project') || el.innerText || '').trim();
                                if (txt && txt.length >= 2 && txt.length <= 45) {
                                    return txt.split('\\n')[0].trim();
                                }
                            }
                        }
                    }
                } catch(e) {}
                return '';
            }

            function postFinished(titleText) {
                postNative({
                    action: 'conversationFinished',
                    projectName: detectProjectName(),
                    title: titleText || lastTitle || document.title || 'Hội thoại Antigravity'
                });
            }

            function getMainContentLength() {
                const main = document.querySelector('main, [role="main"]') || document.body;
                return main && main.innerText ? main.innerText.length : 0;
            }

            function detectActiveStopButton() {
                const buttons = collectDeep(document, 'button, [role="button"], md-icon-button');
                for (let i = 0; i < buttons.length; i++) {
                    const btn = buttons[i];
                    if (btn.disabled || !isElementVisible(btn)) continue;
                    if (isStopButtonElement(btn)) {
                        return true;
                    }
                }
                return false;
            }

            function detectLiveRunningIndicator() {
                const vh = window.innerHeight || 800;
                const candidates = collectDeep(document, '[role="status"], [aria-live], [data-state="running"], [data-status="running"], [aria-busy="true"]');
                for (let i = 0; i < candidates.length; i++) {
                    const el = candidates[i];
                    if (!isElementVisible(el)) continue;
                    const rect = el.getBoundingClientRect();
                    if (rect.height > vh * 0.65) continue;

                    if (el.getAttribute('data-state') === 'running' || el.getAttribute('data-status') === 'running') {
                        return true;
                    }
                    const t = (el.innerText || '').trim();
                    if (t.length > 0 && t.length <= 65) {
                        if (/^\\d+\\s+tasks?\\s+running$/i.test(t) ||
                            /^(thinking|generating|working|running|executing|searching|analyzing|planning|streaming)(\\.{0,3}|…)$/i.test(t)) {
                            return true;
                        }
                    }
                }

                const smallEls = document.querySelectorAll('span, p, div');
                const limit = Math.min(smallEls.length, 450);
                for (let i = 0; i < limit; i++) {
                    const el = smallEls[i];
                    if (el.childElementCount > 1) continue;
                    const t = (el.textContent || '').trim();
                    if (t.length < 5 || t.length > 50) continue;
                    if (/^\\d+\\s+tasks?\\s+running$/i.test(t) ||
                        /^(generating response|thinking\\.\\.\\.|working\\.\\.\\.|executing\\.\\.\\.)/i.test(t)) {
                        if (isElementVisible(el)) {
                            return true;
                        }
                    }
                }
                return false;
            }

            const observer = new MutationObserver(function(mutations) {
                const now = Date.now();
                if (now < settleUntil) return;
                if (location.href !== lastHref) {
                    onRouteChange();
                    return;
                }
                const recentlySent = userSentAt > 0 && (now - userSentAt) <= 600000;
                if (!isBusy && !recentlySent) return;

                let deltaChars = 0;
                for (let i = 0; i < mutations.length; i++) {
                    const m = mutations[i];
                    const target = m.target;
                    const el = target && target.nodeType === 1 ? target : (target ? target.parentElement : null);
                    if (!el) continue;
                    if (el.closest && el.closest('textarea, input, [contenteditable="true"], header, nav')) continue;

                    if (m.type === 'characterData') {
                        deltaChars += Math.abs((target.nodeValue || '').length);
                    } else if (m.type === 'childList' && m.addedNodes && m.addedNodes.length > 0) {
                        for (let j = 0; j < m.addedNodes.length; j++) {
                            const node = m.addedNodes[j];
                            const txt = (node.textContent || '').trim();
                            if (txt.length > 0) deltaChars += txt.length;
                        }
                    }
                }

                if (deltaChars >= 8) {
                    lastContentMutationAt = now;
                    if (recentlySent) {
                        addedCharsSinceUserSend += deltaChars;
                    }
                }
            });

            function startObserver() {
                if (document.body) {
                    observer.observe(document.body, { childList: true, characterData: true, subtree: true });
                } else {
                    setTimeout(startObserver, 300);
                }
            }
            startObserver();

            function check() {
                onRouteChange();
                const now = Date.now();
                const userJustSent = userSentAt > 0 && (now - userSentAt) < 15000;

                if (now < settleUntil && !userJustSent) {
                    if (isBusy) {
                        postNative({ action: 'conversationBusyChanged', busy: false });
                    }
                    isBusy = false;
                    hadExplicitBusyUI = false;
                    idleSince = 0;
                    return;
                }

                const explicitBusy = detectActiveStopButton() || detectLiveRunningIndicator();
                const recentlySent = userSentAt > 0 && (now - userSentAt) <= 600000;
                const activelyStreaming = recentlySent && addedCharsSinceUserSend >= 25 && lastContentMutationAt > 0 && (now - lastContentMutationAt) < 2200;
                const currentlyBusy = explicitBusy || activelyStreaming;

                if (currentlyBusy) {
                    idleSince = 0;
                    if (explicitBusy) {
                        hadExplicitBusyUI = true;
                    }
                    if (!isBusy) {
                        isBusy = true;
                        busyStartTime = now;
                        busyUrl = location.href;
                        busyStartTextLen = getMainContentLength();
                        const h = document.querySelector('h1, h2, [role="heading"], .conversation-title');
                        lastTitle = h ? h.textContent.trim() : document.title;
                        postNative({ action: 'conversationBusyChanged', busy: true, projectName: detectProjectName() });
                    }
                } else if (isBusy) {
                    if (location.href !== busyUrl) {
                        resetState('navigated-away', SETTLE_ROUTE_MS);
                        return;
                    }

                    if (idleSince === 0) {
                        idleSince = now;
                        return;
                    }

                    const idleDuration = now - idleSince;
                    const mutationQuiet = (lastContentMutationAt === 0) || ((now - lastContentMutationAt) >= MUTATION_QUIET_MS);

                    if (idleDuration >= IDLE_CONFIRM_MS && mutationQuiet) {
                        const busyDuration = idleSince - busyStartTime;
                        const currentLen = getMainContentLength();
                        const contentChanged = Math.abs(currentLen - busyStartTextLen) >= 15 || addedCharsSinceUserSend >= 25;
                        const shouldNotify = busyDuration >= MIN_BUSY_MS && (hadExplicitBusyUI || contentChanged);

                        isBusy = false;
                        hadExplicitBusyUI = false;
                        idleSince = 0;
                        addedCharsSinceUserSend = 0;
                        userSentAt = 0;
                        postNative({ action: 'conversationBusyChanged', busy: false });

                        if (shouldNotify && (now - lastNotifiedAt) >= NOTIFY_COOLDOWN_MS) {
                            lastNotifiedAt = now;
                            postFinished(lastTitle);
                        }
                    }
                }
            }

            window.__agCheckCompletionNow = function() {
                check();
            };

            function broadcastToChildren(msg) {
                try {
                    for (let i = 0; i < window.frames.length; i++) {
                        try { window.frames[i].postMessage(msg, '*'); } catch(e) {}
                    }
                } catch(e) {}
            }

            window.__agBroadcastWatcherCommand = function(cmd) {
                if (cmd === 'check') check();
                else if (cmd === 'reset') resetState('native', SETTLE_INITIAL_MS);
                broadcastToChildren({ type: '__AG_WATCHER_CMD__', cmd: cmd });
            };

            window.addEventListener('message', function(ev) {
                const d = ev && ev.data;
                if (d && d.type === '__AG_WATCHER_CMD__') {
                    window.__agBroadcastWatcherCommand(d.cmd);
                }
            });

            setInterval(check, 600);

            // Google Multi-Account Observer (only runs in antigravity.google.* top frame)
            function readActiveAccountState() {
                let email = '';
                let sessionIndex = '';
                try {
                    if (window.WIZ_global_data && typeof window.WIZ_global_data.oPEP7c === 'string') {
                        email = window.WIZ_global_data.oPEP7c.trim();
                    }
                    if (!email && document.documentElement) {
                        const raw = document.documentElement.innerHTML.match(/"oPEP7c"\\s*:\\s*"([^"@\\s]+@[^"\\s]+)"/);
                        if (raw) email = raw[1];
                    }
                    if (!email) {
                        const og = document.querySelector('[aria-label*="@"], [data-email]');
                        if (og) {
                            const txt = og.getAttribute('data-email') || og.getAttribute('aria-label') || '';
                            const m = txt.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/);
                            if (m) email = m[0];
                        }
                    }
                    const um = window.location.pathname.match(/\\/u\\/(\\d+)/) || window.location.search.match(/[?&]authuser=(\\d+)/);
                    if (um) {
                        sessionIndex = um[1];
                    } else if (window.WIZ_global_data && window.WIZ_global_data.QrtxK !== undefined) {
                        sessionIndex = String(window.WIZ_global_data.QrtxK);
                    }
                } catch(e) {}
                return { email: email, sessionIndex: sessionIndex };
            }

            let prevReportedAccountKey = '';
            function reportAccountState(force) {
                try {
                    if (host.indexOf('antigravity.google') === -1) return;
                    const st = readActiveAccountState();
                    const key = st.email + '|' + st.sessionIndex;
                    if (!force && !st.email && !st.sessionIndex) return;
                    if (force || key !== prevReportedAccountKey) {
                        prevReportedAccountKey = key;
                        postNative({
                            action: 'accountStateDetected',
                            email: st.email,
                            sessionIndex: st.sessionIndex,
                            currentUrl: window.location.href
                        });
                    }
                } catch(e) {}
            }

            window.__agReportAccountState = function() {
                reportAccountState(true);
            };

            document.addEventListener('click', function(e) {
                try {
                    const anchor = e.target && e.target.closest ? e.target.closest('a, button, [role="link"], [role="button"], [data-email]') : null;
                    if (!anchor) return;
                    const inAccountBar = anchor.closest && anchor.closest('.boqOnegoogleliteOgbOneGoogleBar, #gb, [role="menu"], [role="dialog"]');
                    const href = anchor.getAttribute('href') || '';
                    const isSwitchHref = /\\/u\\/\\d+|authuser=|AccountChooser|AddSession|ServiceLogin|Logout/i.test(href);
                    if (!inAccountBar && !isSwitchHref) return;

                    let intentEmail = anchor.getAttribute('data-email') || '';
                    if (!intentEmail) {
                        const em = (anchor.innerText || anchor.getAttribute('aria-label') || href).match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/);
                        if (em) intentEmail = em[0];
                    }
                    let intentIdx = '';
                    const um = href.match(/\\/u\\/(\\d+)/) || href.match(/[?&]authuser=(\\d+)/);
                    if (um) intentIdx = um[1];

                    if (isSwitchHref || intentEmail || /\\b(add another account|switch account|sign out|đổi tài khoản|thêm tài khoản)\\b/i.test(anchor.innerText || '')) {
                        postNative({
                            action: 'accountSwitchIntent',
                            email: intentEmail,
                            sessionIndex: intentIdx,
                            href: href
                        });
                    }
                } catch(e) {}
            }, true);

            if (isTopFrame) {
                reportAccountState(true);
                setInterval(function() { reportAccountState(false); }, 1000);
            }
        })();
        """

        let watcherUserScript = WKUserScript(source: watcherScriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(watcherUserScript)

        let popupScriptSource = """
        (function() {
            if (window.__agOgsPopupWatcherActive) return;
            window.__agOgsPopupWatcherActive = true;
            const host = (window.location.hostname || '').toLowerCase();
            if (host.indexOf('ogs.google.') === -1 && host.indexOf('accounts.google.') === -1) return;

            document.addEventListener('click', function(e) {
                try {
                    const target = e.target && e.target.closest ? e.target.closest('a, button, [role="link"], [role="button"], [data-email], [data-identifier], li') : null;
                    if (!target) return;
                    const href = target.getAttribute('href') || '';
                    const rawText = (target.getAttribute('data-email') || target.getAttribute('data-identifier') || target.getAttribute('aria-label') || target.innerText || '').trim();
                    const em = rawText.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/);
                    const um = href.match(/\\/u\\/(\\d+)/) || href.match(/[?&]authuser=(\\d+)/);
                    const isSwitchAction = !!em || !!um || /AccountChooser|AddSession|ServiceLogin|Logout|SignOut/i.test(href) || /\\b(add another account|use another account|sign out)\\b/i.test(rawText);
                    if (isSwitchAction && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityNative) {
                        window.webkit.messageHandlers.antigravityNative.postMessage({
                            action: 'accountSwitchIntent',
                            email: em ? em[0] : '',
                            sessionIndex: um ? um[1] : '',
                            href: href
                        });
                    }
                } catch(e) {}
            }, true);
        })();
        """
        let popupUserScript = WKUserScript(source: popupScriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(popupUserScript)

        let passiveUsageScript = WKUserScript(
            source: UsageQuotaService.shared.buildProbeJavaScript(autoNavigate: false),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(passiveUsageScript)

        let initialRemoteFlag = remoteUiEnabled ? "true" : "false"
        let remoteFeedScriptSource = """
        (function() {
            const host = (window.location.hostname || '').toLowerCase();
            const isTopFrame = (window === window.top);
            if (!isTopFrame && (host.indexOf('ogs.google.') !== -1 || host.indexOf('accounts.google.') !== -1 || host.indexOf('gstatic.') !== -1)) {
                return;
            }
            if (window.__agRemoteFeedInstalled) return;
            window.__agRemoteFeedInstalled = true;

            const isWrapperTop = (isTopFrame && host.indexOf('antigravity.google.') !== -1 && host.indexOf('usercontent') === -1);

            function broadcastRemoteToFrames(cmd) {
                try {
                    for (let i = 0; i < window.frames.length; i++) {
                        try { window.frames[i].postMessage({ type: '__AG_REMOTE_CMD__', cmd: cmd }, '*'); } catch(e) {}
                    }
                } catch(e) {}
            }

            window.__agBroadcastRemoteCommand = function(cmd) {
                if (window.__agHandleRemoteCommand) {
                    window.__agHandleRemoteCommand(cmd);
                }
                broadcastRemoteToFrames(cmd);
            };

            window.addEventListener('message', function(ev) {
                const d = ev && ev.data;
                if (!d || typeof d !== 'object') return;
                if (d.type === '__AG_REMOTE_CMD__' && d.cmd) {
                    window.__agBroadcastRemoteCommand(d.cmd);
                }
            });

            if (isWrapperTop) {
                return;
            }

            let remoteModeActive = \(initialRemoteFlag);
            let lastKnownChatTitle = '';
            let lastKnownHostName = '';
            let lastKnownHostOnline = true;

            function postRemoteMsg(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityNative) {
                        window.webkit.messageHandlers.antigravityNative.postMessage(payload);
                    }
                } catch(e) {}
            }

            function parentOrShadowHost(el) {
                if (!el) return null;
                if (el.parentElement) return el.parentElement;
                const root = el.getRootNode ? el.getRootNode() : null;
                return (root && root.host) ? root.host : null;
            }

            function closestDeep(el, selector) {
                let cur = el;
                while (cur) {
                    if (cur.matches && cur.matches(selector)) return cur;
                    cur = parentOrShadowHost(cur);
                }
                return null;
            }

            function collectElementsDeep(root, selectorList) {
                const results = [];
                const stack = [root || document];
                while (stack.length > 0) {
                    const cur = stack.pop();
                    if (!cur) continue;
                    if (cur.querySelectorAll) {
                        try {
                            const matched = cur.querySelectorAll(selectorList);
                            for (let i = 0; i < matched.length; i++) {
                                results.push(matched[i]);
                            }
                        } catch(e) {}
                        const allChildren = cur.querySelectorAll('*');
                        for (let i = 0; i < allChildren.length; i++) {
                            const child = allChildren[i];
                            if (child.shadowRoot) stack.push(child.shadowRoot);
                            if (child.tagName === 'IFRAME') {
                                try {
                                    if (child.contentDocument) stack.push(child.contentDocument);
                                } catch(e) {}
                            }
                        }
                    }
                }
                return results;
            }

            function collectTextNodesDeep(root) {
                const out = [];
                const stack = [root || document.body || document.documentElement];
                while (stack.length > 0) {
                    const cur = stack.pop();
                    if (!cur) continue;
                    if (cur.nodeType === 3) {
                        if (cur.nodeValue && cur.nodeValue.trim().length > 0) {
                            out.push(cur);
                        }
                        continue;
                    }
                    if (cur.shadowRoot) stack.push(cur.shadowRoot);
                    if (cur.tagName === 'IFRAME') {
                        try {
                            if (cur.contentDocument && cur.contentDocument.body) stack.push(cur.contentDocument.body);
                        } catch(e) {}
                    }
                    const kids = cur.childNodes;
                    if (kids && kids.length > 0) {
                        for (let i = kids.length - 1; i >= 0; i--) {
                            stack.push(kids[i]);
                        }
                    }
                }
                return out;
            }

            function isVisible(el) {
                if (!el) return false;
                let cur = el;
                while (cur) {
                    if (cur.nodeType === 1) {
                        if (cur.getAttribute && (cur.getAttribute('aria-hidden') === 'true' || cur.hasAttribute('hidden') || cur.hasAttribute('inert'))) {
                            return false;
                        }
                        const style = window.getComputedStyle(cur);
                        if (style.display === 'none' || style.visibility === 'hidden' || parseFloat(style.opacity || '1') <= 0.05) {
                            return false;
                        }
                    }
                    cur = parentOrShadowHost(cur);
                }
                if (!el.getBoundingClientRect) return false;
                const r = el.getBoundingClientRect();
                const vw = window.innerWidth || 390;
                return r.width > 0 && r.height > 0 && r.right > 2 && r.left < vw - 2;
            }

            function simulateTap(el) {
                if (!el) return;
                try {
                    const preRect = el.getBoundingClientRect ? el.getBoundingClientRect() : null;
                    if (preRect && preRect.width > 0 && preRect.height > 0 && typeof el.scrollIntoView === 'function') {
                        el.scrollIntoView({ block: 'center' });
                    }
                } catch(e) {}
                try {
                    const r = el.getBoundingClientRect ? el.getBoundingClientRect() : { left: 0, top: 0, width: 0, height: 0 };
                    if (r.width <= 0 || r.height <= 0) {
                        if (typeof el.click === 'function') {
                            el.click();
                            return;
                        }
                    }
                    const cx = r.left + r.width / 2;
                    const cy = r.top + r.height / 2;
                    const common = { bubbles: true, cancelable: true, composed: true, view: window, clientX: cx, clientY: cy };
                    el.dispatchEvent(new PointerEvent('pointerdown', common));
                    el.dispatchEvent(new MouseEvent('mousedown', common));
                    el.dispatchEvent(new PointerEvent('pointerup', common));
                    el.dispatchEvent(new MouseEvent('mouseup', common));
                    if (typeof el.click === 'function') {
                        el.click();
                    } else {
                        el.dispatchEvent(new MouseEvent('click', common));
                    }
                } catch(e) {
                    try { el.click(); } catch(_) {}
                }
            }

            function findInteractiveRow(el) {
                let cur = el;
                let fallbackDiv = null;
                while (cur && cur !== document.body && cur !== document.documentElement) {
                    if (cur.matches && cur.matches('button, [role="button"], [role="listitem"], [role="menuitem"], a, li, [tabindex], [jsaction]')) {
                        return cur;
                    }
                    try {
                        const style = window.getComputedStyle(cur);
                        const r = cur.getBoundingClientRect ? cur.getBoundingClientRect() : null;
                        if (style && style.cursor === 'pointer' && r && r.width >= 100 && r.height >= 26 && r.height <= 96) {
                            fallbackDiv = cur;
                        } else if (!fallbackDiv && cur.tagName === 'DIV' && r && r.width >= 180 && r.height >= 30 && r.height <= 80) {
                            fallbackDiv = cur;
                        }
                    } catch(e) {}
                    cur = parentOrShadowHost(cur);
                }
                return fallbackDiv || el;
            }

            function readHostInfo() {
                if (document.documentElement && document.documentElement.getAttribute('data-ag-remote-chat') === '1') {
                    const existingBack = document.querySelector('[data-ag-chat-back="1"]');
                    if (existingBack && existingBack.isConnected) {
                        return { hostName: lastKnownHostName, isHostOnline: lastKnownHostOnline, hostBtn: null };
                    }
                }
                let hostName = '';
                let isHostOnline = true;
                let hostBtn = null;
                const btns = collectElementsDeep(document, 'button, [role="button"]');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top < 0 || r.top > 75 || r.left < 24 || r.left > 230 || r.width < 48 || r.width > 220) continue;
                    const rawTitle = (b.getAttribute('title') || b.getAttribute('aria-label') || '').trim();
                    const rawInner = (b.innerText || '').replace(/\\s+/g, ' ').trim();
                    if (/\\b(back|arrow|return|quay lại|rename|edit|conversation)\\b/i.test(rawTitle)) continue;
                    const candidate = (rawTitle && rawTitle.length >= 2 && !/^(select|choose|host|device|menu)/i.test(rawTitle)) ? rawTitle : rawInner;
                    if (candidate && candidate.length >= 2 && candidate.length <= 40) {
                        hostName = candidate.replace(/[\\u2022\\u25CF\\s]+$/g, '').trim();
                        hostBtn = b;
                        const html = (b.innerHTML || '').toLowerCase();
                        if (/red|orange|offline|disconnected|#ef4444|#f97316/i.test(html)) {
                            isHostOnline = false;
                        }
                        break;
                    }
                }
                if (hostName) {
                    lastKnownHostName = hostName;
                    lastKnownHostOnline = isHostOnline;
                }
                return { hostName: hostName, isHostOnline: isHostOnline, hostBtn: hostBtn };
            }

            function hasTopBarSettingsButton() {
                const btns = collectElementsDeep(document, '[data-testid*="settings" i], [aria-label*="settings" i], [title*="settings" i], [class*="mobile-open-settings"]');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top >= 0 && r.top <= 75) {
                        return true;
                    }
                }
                return false;
            }

            function hasHomeSectionHeading() {
                const tNodes = collectTextNodesDeep(document.body || document.documentElement);
                for (let i = 0; i < tNodes.length; i++) {
                    const txt = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (/^(?:pinned|pinned\\s+conversations|projects|plugins|conversations)(\\s*[\\u2304v\\u203A>])?$/i.test(txt)) {
                        const p = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                        if (p && isVisible(p)) {
                            const r = p.getBoundingClientRect();
                            if (r.top >= 44) return true;
                        }
                    }
                }
                return false;
            }

            function hasExplicitBackButton() {
                const btns = collectElementsDeep(document, 'button, [role="button"]');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top >= 0 && r.top <= 75 && r.left >= 0 && r.left <= 60 && r.width <= 56 && r.height <= 56) {
                        const meta = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.getAttribute('data-testid') || '')).toLowerCase();
                        if (/\\b(back|arrow|return|quay lại)\\b/i.test(meta) && !/logo|antigravity|brand|home/i.test(meta)) {
                            return true;
                        }
                    }
                }
                return false;
            }

            function isOnHomeScreen(hostInfo) {
                if (hasTopBarSettingsButton()) return true;
                if (hasHomeSectionHeading()) return true;
                if (hostInfo && hostInfo.hostBtn && hostInfo.hostName && hostInfo.hostName.length > 0 && !hasExplicitBackButton()) {
                    return true;
                }
                return false;
            }

            function findBackButtonInTopBar(hostInfo) {
                if (isOnHomeScreen(hostInfo)) return null;
                const cached = document.querySelector('[data-ag-chat-back="1"]');
                if (cached && cached.isConnected) {
                    return cached;
                }
                const btns = collectElementsDeep(document, 'button, [role="button"], a');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top >= 0 && r.top <= 75 && r.left >= 0 && r.left <= 65 && r.width <= 60 && r.height <= 60) {
                        const aria = (b.getAttribute('aria-label') || b.getAttribute('title') || b.innerText || '').toLowerCase();
                        const meta = (aria + ' ' + (b.id || '') + ' ' + (typeof b.className === 'string' ? b.className : '') + ' ' + (b.getAttribute('data-testid') || '')).toLowerCase();
                        const img = b.querySelector ? b.querySelector('img[alt]') : null;
                        const imgAlt = img ? (img.getAttribute('alt') || '').toLowerCase() : '';
                        if (/logo|antigravity|brand|home/i.test(meta) || /logo|antigravity|brand|home/i.test(imgAlt)) {
                            continue;
                        }
                        const isButtonRole = (b.tagName === 'BUTTON' || b.getAttribute('role') === 'button');
                        if (/back|arrow|return|quay lại/i.test(aria) || (isButtonRole && b.querySelector && b.querySelector('svg') && r.left >= 4)) {
                            return b;
                        }
                    }
                }
                return null;
            }

            function ensureRemoteChatStyleTag() {
                const styleId = '__ag_remote_chat_css__';
                let styleEl = document.getElementById(styleId);
                if (!styleEl) {
                    styleEl = document.createElement('style');
                    styleEl.id = styleId;
                    styleEl.textContent = [
                        '[data-ag-remote-hidden-header="1"] {',
                        '  height: 0 !important;',
                        '  min-height: 0 !important;',
                        '  max-height: 0 !important;',
                        '  padding-top: 0 !important;',
                        '  padding-bottom: 0 !important;',
                        '  margin-top: 0 !important;',
                        '  margin-bottom: 0 !important;',
                        '  border: 0 !important;',
                        '  overflow: hidden !important;',
                        '  opacity: 0 !important;',
                        '  pointer-events: none !important;',
                        '}',
                        'html[data-ag-remote-chat="1"] body {',
                        '  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif !important;',
                        '  -webkit-font-smoothing: antialiased;',
                        '}'
                    ].join('\\n');
                    (document.head || document.documentElement).appendChild(styleEl);
                }
                return styleEl;
            }

            function findChatHeaderContainer(backBtn) {
                const existing = document.querySelector('[data-ag-remote-hidden-header="1"]');
                if (existing && existing.isConnected) return existing;
                if (!backBtn) return null;
                const vw = window.innerWidth || 390;
                let best = null;
                let cur = parentOrShadowHost(backBtn);
                while (cur && cur !== document.body && cur !== document.documentElement) {
                    if (cur.getBoundingClientRect) {
                        const r = cur.getBoundingClientRect();
                        if (r.top >= -4 && r.top <= 24 && r.height >= 36 && r.height <= 80 && r.width >= vw * 0.78) {
                            best = cur;
                        } else if (r.height > 96) {
                            break;
                        }
                    }
                    cur = parentOrShadowHost(cur);
                }
                return best;
            }

            function clearRemoteChatChrome() {
                if (document.documentElement) {
                    document.documentElement.removeAttribute('data-ag-remote-chat');
                }
                const attrs = ['data-ag-remote-hidden-header', 'data-ag-chat-back', 'data-ag-chat-more', 'data-ag-chat-panel'];
                for (let i = 0; i < attrs.length; i++) {
                    const els = document.querySelectorAll('[' + attrs[i] + ']');
                    for (let j = 0; j < els.length; j++) {
                        els[j].removeAttribute(attrs[i]);
                    }
                }
            }

            function applyRemoteChatChrome(shouldHideHeader, backBtn) {
                ensureRemoteChatStyleTag();
                if (!shouldHideHeader || !remoteModeActive) {
                    clearRemoteChatChrome();
                    return;
                }
                if (document.documentElement) {
                    document.documentElement.setAttribute('data-ag-remote-chat', '1');
                }
                const headerContainer = findChatHeaderContainer(backBtn);
                if (!headerContainer) return;

                if (backBtn) {
                    backBtn.setAttribute('data-ag-chat-back', '1');
                }

                if (!headerContainer.getAttribute('data-ag-remote-hidden-header')) {
                    const vw = window.innerWidth || 390;
                    const controls = collectElementsDeep(headerContainer, 'button, [role="button"]');
                    let moreTagged = false;
                    let panelTagged = false;
                    for (let i = 0; i < controls.length; i++) {
                        const c = controls[i];
                        if (c === backBtn) continue;
                        if (!isVisible(c)) continue;
                        const r = c.getBoundingClientRect();
                        const meta = ((c.getAttribute('aria-label') || '') + ' ' + (c.getAttribute('title') || '') + ' ' + (c.getAttribute('data-testid') || '')).toLowerCase();
                        if (/feedback|bug|report|account|profile|avatar|google/i.test(meta)) continue;
                        if (!moreTagged && (/\\b(more|menu|options|actions)\\b/i.test(meta) || (r.left > vw * 0.5 && r.left < vw * 0.74))) {
                            c.setAttribute('data-ag-chat-more', '1');
                            moreTagged = true;
                        } else if (!panelTagged && (/\\b(panel|sidebar|artifact|drawer|review|toggle)\\b/i.test(meta) || (r.left >= vw * 0.66 && r.left < vw * 0.84))) {
                            c.setAttribute('data-ag-chat-panel', '1');
                            panelTagged = true;
                        }
                    }
                    headerContainer.setAttribute('data-ag-remote-hidden-header', '1');
                }
            }

            function detectChatState(sections, hostInfo) {
                if (isOnHomeScreen(hostInfo)) {
                    lastKnownChatTitle = '';
                    return { isInChatView: false, activeChatTitle: '', backBtn: null };
                }
                const backBtn = findBackButtonInTopBar(hostInfo);
                const hasListSections = sections.length > 0;
                if (backBtn && !hasListSections) {
                    const isHiddenHeader = !!document.querySelector('[data-ag-remote-hidden-header="1"]');
                    let activeTitle = isHiddenHeader ? lastKnownChatTitle : '';
                    if (!activeTitle) {
                        const tNodes = collectTextNodesDeep(document.body);
                        for (let i = 0; i < tNodes.length; i++) {
                            const p = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                            if (!p || !isVisible(p)) continue;
                            const r = p.getBoundingClientRect();
                            if (r.top >= 0 && r.top <= 75 && r.left > 44 && r.left < 280) {
                                const txt = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                                if (txt.length >= 2 && txt.length <= 60) {
                                    activeTitle = txt;
                                    break;
                                }
                            }
                        }
                    }
                    if (activeTitle) lastKnownChatTitle = activeTitle;
                    return { isInChatView: true, activeChatTitle: activeTitle, backBtn: backBtn };
                }
                return { isInChatView: false, activeChatTitle: '', backBtn: null };
            }

            const TIME_TOKEN_RE = /^(?:just\\s*now|now|vừa\\s*xong|\\d+\\s*(?:s|sec|secs|m|min|mins|h|hr|hrs|d|day|days|w|wk|wks|mo|y|yr|ph|g|ngày|tuần|tháng|năm))$/i;
            const SKIP_TEXT_RE = /^(?:plugins|customizations|ask anything.*|orchestrator|gemini.*|claude.*|gpt.*|skip to main content|feedback|settings|cài đặt|search|tìm kiếm|unread)$/i;
            const NOTE_TEXT_RE = /^(?:\\d+\\s+pinned\\s+conversations?|no\\s+conversations?|no\\s+pinned\\s+conversations?)$/i;

            function extractRemoteSections() {
                const vh = window.innerHeight || 844;
                const vw = window.innerWidth || 390;
                const openDialogs = collectElementsDeep(document, '[role="dialog"], [aria-modal="true"], dialog, md-dialog').filter(isVisible);

                function insideOpenDialog(el) {
                    for (let i = 0; i < openDialogs.length; i++) {
                        if (openDialogs[i].contains(el)) return true;
                    }
                    return false;
                }

                // Locate bottom composer container so we exclude its text without clipping scrolled rows
                let composerContainer = null;
                const composerInputs = collectElementsDeep(document, 'textarea, [contenteditable="true"]').filter(isVisible);
                for (let i = 0; i < composerInputs.length; i++) {
                    const inp = composerInputs[i];
                    let cur = inp;
                    let candidate = inp;
                    while (cur && cur !== document.body && cur !== document.documentElement) {
                        const cr = cur.getBoundingClientRect ? cur.getBoundingClientRect() : null;
                        if (cr && cr.height <= 220 && cr.top > vh * 0.55) {
                            candidate = cur;
                        } else if (cr && cr.height > 220) {
                            break;
                        }
                        cur = parentOrShadowHost(cur);
                    }
                    composerContainer = candidate;
                    break;
                }

                // Collect visual lines of list area
                const tNodes = collectTextNodesDeep(document.body || document.documentElement);
                const pieces = [];
                for (let i = 0; i < tNodes.length; i++) {
                    const node = tNodes[i];
                    const txt = (node.nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!txt) continue;
                    const parent = node.parentElement || parentOrShadowHost(node);
                    if (!parent || !isVisible(parent)) continue;
                    if (insideOpenDialog(parent)) continue;
                    if (composerContainer && composerContainer.contains(parent)) continue;
                    if (closestDeep(parent, 'textarea, [contenteditable="true"], input, form, footer')) continue;
                    try {
                        const range = document.createRange();
                        range.selectNodeContents(node);
                        const r = range.getBoundingClientRect();
                        if (r.width <= 0 || r.height <= 0) continue;
                        if (r.top < 54) continue;
                        pieces.push({ text: txt, top: r.top, left: r.left, right: r.right, el: parent });
                    } catch(e) {}
                }

                pieces.sort(function(a, b) {
                    if (Math.abs(a.top - b.top) > 10) return a.top - b.top;
                    return a.left - b.left;
                });

                const rows = [];
                for (let i = 0; i < pieces.length; i++) {
                    const p = pieces[i];
                    if (rows.length === 0 || Math.abs(p.top - rows[rows.length - 1].anchorTop) > 11) {
                        rows.push({ anchorTop: p.top, items: [p] });
                    } else {
                        rows[rows.length - 1].items.push(p);
                    }
                }

                const sections = [];
                let currentSection = null;
                let inProjectsArea = false;
                let convCounter = 0;

                function ensureSection(title, kind, hasNewBtn) {
                    if (currentSection && currentSection.title === title && currentSection.kind === kind) {
                        return currentSection;
                    }
                    const sec = {
                        id: kind + '_' + title.toLowerCase().replace(/[^a-z0-9]+/g, '_'),
                        title: title,
                        kind: kind,
                        hasNewButton: !!hasNewBtn,
                        items: []
                    };
                    sections.push(sec);
                    currentSection = sec;
                    return sec;
                }

                for (let i = 0; i < rows.length; i++) {
                    const r = rows[i];
                    r.items.sort(function(a, b) { return a.left - b.left; });
                    const rowTexts = r.items.map(function(it) { return it.text; });
                    const joined = rowTexts.join(' ').trim();
                    if (!joined || SKIP_TEXT_RE.test(joined) || NOTE_TEXT_RE.test(joined)) continue;

                    const lowerJoined = joined.toLowerCase();
                    if (/^(pinned|pinned\\s+conversations)(\\s*[\\u2304v\\u203A>])?$/i.test(lowerJoined)) {
                        inProjectsArea = false;
                        ensureSection('Đã ghim', 'pinned', false);
                        continue;
                    }
                    if (/^projects(\\s*[\\u2304v\\u203A>])?$/i.test(lowerJoined)) {
                        inProjectsArea = true;
                        currentSection = null;
                        continue;
                    }
                    if (/^conversations(\\s*[\\u2304v\\u203A>])?$/i.test(lowerJoined)) {
                        inProjectsArea = false;
                        ensureSection('Hội thoại', 'conversations', false);
                        continue;
                    }

                    // Check trailing time token
                    let timeText = '';
                    let titleParts = [];
                    for (let k = 0; k < r.items.length; k++) {
                        const tok = r.items[k].text;
                        if (k === r.items.length - 1 && r.items[k].left > vw * 0.62 && TIME_TOKEN_RE.test(tok)) {
                            timeText = tok;
                        } else if (!/^[+\\u2022]+$/.test(tok)) {
                            titleParts.push(tok);
                        }
                    }

                    const mainTitle = titleParts.join(' ').trim();
                    if (!mainTitle || SKIP_TEXT_RE.test(mainTitle) || NOTE_TEXT_RE.test(mainTitle)) continue;

                    const primaryEl = r.items[0].el;
                    const rowContainer = findInteractiveRow(primaryEl);
                    const hasPlusBtn = !!(rowContainer && rowContainer.querySelector && (
                        rowContainer.querySelector('[aria-label*="new" i], [aria-label*="add" i], [title*="new" i]') ||
                        (rowTexts.length >= 2 && rowTexts[rowTexts.length - 1] === '+')
                    ));
                    const isLeftAlignedHeader = (r.items[0].left < 75);

                    // Project folder header inside Projects section (no time token, has + button or sits above indented conversations)
                    if (inProjectsArea && !timeText && (hasPlusBtn || isLeftAlignedHeader) && mainTitle.length <= 42) {
                        const nextRow = (i + 1 < rows.length) ? rows[i + 1] : null;
                        const nextIsIndentedOrTimed = nextRow && (
                            nextRow.items[0].left > r.items[0].left + 6 ||
                            TIME_TOKEN_RE.test(nextRow.items[nextRow.items.length - 1].text)
                        );
                        if (hasPlusBtn || nextIsIndentedOrTimed) {
                            if (rowContainer) {
                                rowContainer.setAttribute('data-ag-project-name', mainTitle);
                            }
                            ensureSection(mainTitle, 'project', true);
                            continue;
                        }
                    }

                    // Subtitle detection (e.g. Pinned item has project folder name on row right below at same top+18px)
                    let subtitle = null;
                    if (!timeText && i + 1 < rows.length) {
                        const nxt = rows[i + 1];
                        const dy = nxt.anchorTop - r.anchorTop;
                        if (dy > 10 && dy < 30 && nxt.items.length === 1 && nxt.items[0].left >= r.items[0].left && !TIME_TOKEN_RE.test(nxt.items[0].text)) {
                            const subCandidate = nxt.items[0].text;
                            if (subCandidate.length <= 36 && !SKIP_TEXT_RE.test(subCandidate)) {
                                subtitle = subCandidate;
                                i++;
                            }
                        }
                    }

                    const sec = currentSection || ensureSection('Hội thoại', 'conversations', false);
                    const domId = 'ag_conv_' + (convCounter++);
                    if (rowContainer) {
                        rowContainer.setAttribute('data-ag-remote-id', domId);
                    }
                    const isBusy = !!(rowContainer && rowContainer.querySelector && rowContainer.querySelector('[role="progressbar"], .animate-spin'));
                    sec.items.push({
                        id: sec.id + '_' + mainTitle.slice(0, 28) + '_' + convCounter,
                        domId: domId,
                        title: mainTitle,
                        timeText: timeText,
                        subtitle: subtitle,
                        isBusy: isBusy,
                        sectionTitle: sec.title
                    });
                }

                return sections.filter(function(s) { return s.items.length > 0; });
            }

            let lastSentFeedHash = '';
            function publishRemoteFeed(force) {
                const hostInfo = readHostInfo();
                const sections = extractRemoteSections();
                const chatState = detectChatState(sections, hostInfo);
                applyRemoteChatChrome(chatState.isInChatView, chatState.backBtn);
                const payload = {
                    action: 'remoteFeedUpdated',
                    hostName: hostInfo.hostName,
                    isHostOnline: hostInfo.isHostOnline,
                    isInChatView: chatState.isInChatView,
                    activeChatTitle: chatState.activeChatTitle,
                    sections: sections
                };
                const hash = JSON.stringify(payload);
                if (!force && hash === lastSentFeedHash) return;
                lastSentFeedHash = hash;
                postRemoteMsg(payload);
            }

            window.__agHandleRemoteCommand = function(cmd) {
                if (!cmd || !cmd.type) return;
                if (cmd.type === 'setRemoteMode') {
                    remoteModeActive = !!cmd.enabled;
                    publishRemoteFeed(true);
                } else if (cmd.type === 'refresh') {
                    if (cmd.clickWebRefresh) {
                        const btns = collectElementsDeep(document, 'button, [role="button"]');
                        for (let i = 0; i < btns.length; i++) {
                            const b = btns[i];
                            if (!isVisible(b)) continue;
                            const r = b.getBoundingClientRect();
                            if (r.top <= 75) {
                                const aria = (b.getAttribute('aria-label') || b.getAttribute('title') || '').toLowerCase();
                                if (/refresh|reload|tải lại/i.test(aria)) {
                                    simulateTap(b);
                                    break;
                                }
                            }
                        }
                    }
                    setTimeout(function() { publishRemoteFeed(true); }, 320);
                } else if (cmd.type === 'openConversation') {
                    let target = cmd.domId ? document.querySelector('[data-ag-remote-id="' + cmd.domId + '"]') : null;
                    if (!target && cmd.title) {
                        const tNodes = collectTextNodesDeep(document.body);
                        for (let i = 0; i < tNodes.length; i++) {
                            const txt = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                            if (txt === cmd.title) {
                                const p = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                                if (p && isVisible(p)) {
                                    target = findInteractiveRow(p);
                                    break;
                                }
                            }
                        }
                    }
                    if (target) {
                        simulateTap(target);
                    }
                } else if (cmd.type === 'startNewConversation') {
                    if (cmd.projectName) {
                        const projEl = document.querySelector('[data-ag-project-name="' + cmd.projectName.replace(/"/g, '\\"') + '"]');
                        if (projEl) {
                            const plusBtn = projEl.querySelector('button, [role="button"]') || projEl;
                            simulateTap(plusBtn);
                            return;
                        }
                    }
                    const inputEl = collectElementsDeep(document, 'textarea, [contenteditable="true"]').find(isVisible);
                    if (inputEl) {
                        try { inputEl.focus(); } catch(e) {}
                        simulateTap(inputEl);
                    } else {
                        const newBtn = collectElementsDeep(document, '[aria-label*="new" i], [title*="new" i]').find(isVisible);
                        if (newBtn) simulateTap(newBtn);
                    }
                } else if (cmd.type === 'goBackToList') {
                    const backBtn = document.querySelector('[data-ag-chat-back="1"]') || findBackButtonInTopBar(readHostInfo());
                    clearRemoteChatChrome();
                    lastKnownChatTitle = '';
                    if (backBtn) {
                        simulateTap(backBtn);
                    }
                    setTimeout(function() { publishRemoteFeed(true); }, 320);
                } else if (cmd.type === 'toggleChatPanel') {
                    const panelBtn = document.querySelector('[data-ag-chat-panel="1"]');
                    if (panelBtn) simulateTap(panelBtn);
                } else if (cmd.type === 'openChatWebMenu') {
                    const moreBtn = document.querySelector('[data-ag-chat-more="1"]');
                    if (moreBtn) simulateTap(moreBtn);
                } else if (cmd.type === 'openWebSettings') {
                    const setBtn = collectElementsDeep(document, '[data-testid*="settings" i], [aria-label*="settings" i], [title*="settings" i]').find(isVisible);
                    if (setBtn) simulateTap(setBtn);
                } else if (cmd.type === 'openHostPicker') {
                    const hostInfo = readHostInfo();
                    if (hostInfo.hostBtn) simulateTap(hostInfo.hostBtn);
                }
            };

            let feedDebounce = null;
            const feedObserver = new MutationObserver(function() {
                if (feedDebounce) return;
                feedDebounce = setTimeout(function() {
                    feedDebounce = null;
                    publishRemoteFeed(false);
                }, 260);
            });
            if (document.body) {
                feedObserver.observe(document.body, { childList: true, characterData: true, subtree: true });
            }
            setTimeout(function() { publishRemoteFeed(true); }, 800);
            setTimeout(function() { publishRemoteFeed(false); }, 2200);
        })();
        """
        let remoteFeedUserScript = WKUserScript(source: remoteFeedScriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(remoteFeedUserScript)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        webView.scrollView.scrollIndicatorInsets = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        webView.backgroundColor = .systemBackground

        containerViewController.attachWebView(webView)

        hasCompletedInitialAccountCheck.remove(ws.id)
        hasAttemptedAccountMismatchRecovery.remove(ws.id)
        if let targetUrl = buildEffectiveUrl(for: ws) {
            isProgrammaticAccountNavigation.insert(ws.id)
            webView.load(URLRequest(url: targetUrl))
        }

        webViews[ws.id] = webView
        return webView
    }

    func switchWorkspace(to id: String, jumpToWorkspaceTab: Bool = true) {
        if jumpToWorkspaceTab {
            selectedTab = .workspace
        }
        guard id != activeWorkspaceId else { return }
        activeWorkspaceId = id
        WorkspaceStore.shared.setActiveWorkspaceId(id)

        remoteFeed = nil
        isViewingConversation = false
        activeConversationTitle = ""
        updateActiveVisibility()
        syncNavigationState()
        suppressNotifications(for: 3.5)
        dispatchWakeupEventsToActiveWebView()
        webViews[id]?.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'refresh', clickWebRefresh:false});", completionHandler: nil)
        UsageQuotaService.shared.activeContextDidChange(workspace: activeWorkspace, liveUrl: activeLiveWebUrl, forceRefreshIfVisibleTab: selectedTab)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func updateActiveVisibility() {
        for (wsId, wv) in webViews {
            wv.isHidden = (wsId != activeWorkspaceId)
        }
    }

    private func syncNavigationState() {
        guard let activeWv = webViews[activeWorkspaceId] else {
            canGoBack = false
            canGoForward = false
            backHistoryItems = []
            isOnGoogleAuthPage = false
            return
        }
        canGoBack = activeWv.canGoBack
        canGoForward = activeWv.canGoForward
        backHistoryItems = Array(activeWv.backForwardList.backList.suffix(8).reversed())
        isOnGoogleAuthPage = (activeWv.url?.host?.lowercased().contains("accounts.google.") == true)
    }

    // MARK: - Primary Workspace Navigation & Zoom Actions
    func toggleFullscreen() {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
            isFullscreen.toggle()
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func goBack() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let activeWv = webViews[activeWorkspaceId] else { return }
        if activeWv.canGoBack {
            suppressNotifications(for: 4.5, resetWebViewWatcher: true)
            activeWv.goBack()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.syncNavigationState()
            }
        } else {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
    }

    func goToHistoryItem(_ item: WKBackForwardListItem) {
        guard let activeWv = webViews[activeWorkspaceId] else { return }
        suppressNotifications(for: 4.5, resetWebViewWatcher: true)
        activeWv.go(to: item)
        syncNavigationState()
    }

    func goHome() {
        if remoteUiEnabled {
            returnToRemoteHome()
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let ws = activeWorkspace,
              let wv = webViews[activeWorkspaceId] else { return }

        suppressNotifications(for: 5.5, resetWebViewWatcher: true)
        selectedTab = .workspace

        if let targetUrl = buildEffectiveUrl(for: ws) {
            isProgrammaticAccountNavigation.insert(ws.id)
            let targetStr = targetUrl.absoluteString
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            let js = """
            (function() {
                try {
                    if (window.location.href === '\(targetStr)') {
                        window.location.reload();
                    } else {
                        window.location.href = '\(targetStr)';
                    }
                } catch(e) {
                    window.location.href = '\(targetStr)';
                }
            })();
            """
            wv.evaluateJavaScript(js) { [weak wv] _, error in
                if error != nil {
                    wv?.load(URLRequest(url: targetUrl))
                }
            }
        }
    }

    func openRemoteConversation(_ item: RemoteConversationItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        activeConversationTitle = item.title
        isViewingConversation = true
        guard let activeWv = webViews[activeWorkspaceId] else { return }
        let safeDomId = item.domId.replacingOccurrences(of: "'", with: "\\'")
        let safeTitle = item.title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
        let js = "window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'openConversation', domId:'\(safeDomId)', title:'\(safeTitle)'});"
        activeWv.evaluateJavaScript(js, completionHandler: nil)
    }

    func startNewRemoteConversation(inProject projectName: String? = nil) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let projectName = projectName, !projectName.isEmpty {
            activeConversationTitle = "Mới • \(projectName)"
        } else {
            activeConversationTitle = "Hội thoại mới"
        }
        isViewingConversation = true
        guard let activeWv = webViews[activeWorkspaceId] else { return }
        let proj = (projectName ?? "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let js = "window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'startNewConversation', projectName:'\(proj)'});"
        activeWv.evaluateJavaScript(js, completionHandler: nil)
    }

    func returnToRemoteHome() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isViewingConversation = false
        activeConversationTitle = ""
        selectedTab = .workspace
        if let activeWv = webViews[activeWorkspaceId] {
            activeWv.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'goBackToList'});", completionHandler: nil)
        }
        refreshRemoteFeed(clickWebRefresh: false)
    }

    func refreshRemoteFeed(clickWebRefresh: Bool = true) {
        isRefreshingRemoteFeed = true
        remoteRefreshTimeoutTask?.cancel()
        remoteRefreshTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.isRefreshingRemoteFeed = false
        }
        if let activeWv = webViews[activeWorkspaceId] {
            let clickStr = clickWebRefresh ? "true" : "false"
            activeWv.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'refresh', clickWebRefresh:\(clickStr)});", completionHandler: nil)
            UsageQuotaService.shared.syncAlongsideWorkspaceIfNeeded(workspace: activeWorkspace, liveUrl: activeWv.url, delaySeconds: 0.4)
        }
    }

    func openAntigravityWebSettings() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        activeConversationTitle = "Cài Đặt Web Antigravity"
        isViewingConversation = true
        webViews[activeWorkspaceId]?.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'openWebSettings'});", completionHandler: nil)
    }

    func toggleChatPanel() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        webViews[activeWorkspaceId]?.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'toggleChatPanel'});", completionHandler: nil)
    }

    func openChatWebMenu() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        webViews[activeWorkspaceId]?.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'openChatWebMenu'});", completionHandler: nil)
    }

    func reloadActiveTab() {
        guard let active = webViews[activeWorkspaceId],
              let ws = activeWorkspace else { return }
        suppressNotifications(for: 6.0, resetWebViewWatcher: true)
        reloadWebViewPreservingAccount(active, for: ws)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func reloadWorkspace(_ ws: RemoteWorkspace) {
        if let wv = webViews[ws.id] {
            suppressNotifications(for: 6.0, resetWebViewWatcher: ws.id == activeWorkspaceId)
            reloadWebViewPreservingAccount(wv, for: ws)
        }
    }

    func adjustZoom(by delta: CGFloat) {
        let newZoom = max(0.7, min(2.2, currentZoom + delta))
        setZoom(newZoom)
    }

    func setZoom(_ zoom: CGFloat) {
        currentZoom = (zoom * 10).rounded() / 10.0
        UserDefaults.standard.set(Double(currentZoom), forKey: keyPageZoom)
        for (_, wv) in webViews {
            applyZoom(currentZoom, to: wv)
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func applyZoom(_ zoom: CGFloat, to webView: WKWebView) {
        webView.pageZoom = zoom
        let percent = Int(zoom * 100)
        webView.evaluateJavaScript("if (document.body) { document.body.style.zoom = '\(percent)%'; }", completionHandler: nil)
    }

    // MARK: - Project CRUD & QR Handling
    func renameWorkspace(_ ws: RemoteWorkspace, newName: String) {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = workspaces.firstIndex(where: { $0.id == ws.id }) else { return }
        workspaces[idx].name = clean
        WorkspaceStore.shared.saveWorkspaces(workspaces)
    }

    func updateWorkspaceUrl(_ ws: RemoteWorkspace, newUrl: String) {
        let clean = newUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = workspaces.firstIndex(where: { $0.id == ws.id }) else { return }
        let parsed = WorkspaceStore.shared.parseGoogleRemoteUrl(clean)
        workspaces[idx].url = parsed.url
        if let sid = parsed.sessionId { workspaces[idx].sessionId = sid }
        if let email = parsed.email {
            workspaces[idx].accountEmail = email
            workspaces[idx].isAccountExplicitlySelected = true
        }
        if let sIdx = parsed.sessionIndex {
            workspaces[idx].sessionIndex = sIdx
            workspaces[idx].isAccountExplicitlySelected = true
        }
        WorkspaceStore.shared.saveWorkspaces(workspaces)

        if let wv = webViews[ws.id],
           let targetUrl = buildEffectiveUrl(for: workspaces[idx]) {
            isProgrammaticAccountNavigation.insert(ws.id)
            wv.load(URLRequest(url: targetUrl))
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func removeWorkspace(_ ws: RemoteWorkspace) {
        guard workspaces.count > 1,
              let idx = workspaces.firstIndex(where: { $0.id == ws.id }) else { return }

        if let wv = webViews[ws.id] {
            wv.stopLoading()
            wv.removeFromSuperview()
            webViews.removeValue(forKey: ws.id)
        }

        workspaces.remove(at: idx)
        if workspaces.isEmpty {
            workspaces = [WorkspaceStore.defaultWorkspace]
        }
        WorkspaceStore.shared.saveWorkspaces(workspaces)

        if activeWorkspaceId == ws.id {
            activeWorkspaceId = workspaces.first?.id ?? ""
            WorkspaceStore.shared.setActiveWorkspaceId(activeWorkspaceId)
        }

        updateActiveVisibility()
        syncNavigationState()
    }

    func handleScannedWorkspace(url: String, customName: String?) {
        let parsed = WorkspaceStore.shared.parseGoogleRemoteUrl(url)

        if let existingIdx = workspaces.firstIndex(where: { (parsed.sessionId != nil && $0.sessionId == parsed.sessionId) || $0.url == parsed.url }) {
            workspaces[existingIdx].url = parsed.url
            if let sid = parsed.sessionId { workspaces[existingIdx].sessionId = sid }
            if let email = parsed.email {
                workspaces[existingIdx].accountEmail = email
                workspaces[existingIdx].isAccountExplicitlySelected = true
            }
            if let sIdx = parsed.sessionIndex {
                workspaces[existingIdx].sessionIndex = sIdx
                workspaces[existingIdx].isAccountExplicitlySelected = true
            }
            WorkspaceStore.shared.saveWorkspaces(workspaces)

            let existingId = workspaces[existingIdx].id
            if let wv = webViews[existingId],
               let targetUrl = buildEffectiveUrl(for: workspaces[existingIdx]) {
                isProgrammaticAccountNavigation.insert(existingId)
                wv.load(URLRequest(url: targetUrl))
            }
            switchWorkspace(to: existingId, jumpToWorkspaceTab: true)
            return
        }

        let newId = "ws_\(Int(Date().timeIntervalSince1970))"
        let name = customName ?? parsed.suggestedName
        let newWs = RemoteWorkspace(
            id: newId,
            name: name,
            url: parsed.url,
            sessionId: parsed.sessionId,
            accountEmail: parsed.email,
            sessionIndex: parsed.sessionIndex,
            isAccountExplicitlySelected: (parsed.email != nil || parsed.sessionIndex != nil),
            colorHex: "#2563EB"
        )

        workspaces.append(newWs)
        WorkspaceStore.shared.saveWorkspaces(workspaces)

        _ = ensureWebView(for: newWs)
        switchWorkspace(to: newId, jumpToWorkspaceTab: true)
    }

    func navigateToGoogleLogin() {
        guard let active = webViews[activeWorkspaceId],
              let ws = activeWorkspace else { return }
        let baseStr = WorkspaceStore.shared.cleanContinueTargetUrl(from: ws.url)
        var chooser = URLComponents(string: "https://accounts.google.com/AccountChooser")
        chooser?.queryItems = [URLQueryItem(name: "continue", value: baseStr)]
        if let loginUrl = chooser?.url {
            pendingAccountSwitchTimestamps[ws.id] = Date()
            isProgrammaticAccountNavigation.remove(ws.id)
            hasAttemptedAccountMismatchRecovery.remove(ws.id)
            isOnGoogleAuthPage = true
            isViewingConversation = true
            selectedTab = .workspace
            active.load(URLRequest(url: loginUrl))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    func clearCacheAndReload() {
        let dataStore = WKWebsiteDataStore.default()
        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        dataStore.removeData(ofTypes: dataTypes, modifiedSince: Date(timeIntervalSince1970: 0)) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                for i in 0..<self.workspaces.count {
                    self.workspaces[i].accountEmail = nil
                    self.workspaces[i].sessionIndex = nil
                    self.workspaces[i].isAccountExplicitlySelected = false
                    self.workspaces[i].url = WorkspaceStore.shared.applySessionIndex("0", accountEmail: nil, clearEmail: true, to: self.workspaces[i].url)
                }
                WorkspaceStore.shared.saveWorkspaces(self.workspaces)
                self.pendingAccountSwitchTimestamps.removeAll()
                self.hasAttemptedAccountMismatchRecovery.removeAll()
                self.reloadActiveTab()
                self.showCacheClearedAlert = true
            }
        }
    }

    func recoverWebViewFromBinaryIfNeeded() {
        guard let activeWs = activeWorkspace,
              let wv = webViews[activeWorkspaceId] else { return }
        let curUrl = wv.url?.absoluteString.lowercased() ?? ""
        if curUrl.contains(".ipa") || curUrl.contains("/releases/download/") {
            if let targetUrl = buildEffectiveUrl(for: activeWs) {
                wv.load(URLRequest(url: targetUrl))
            }
        }
    }

    func confirmPendingDownload() {
        guard let prompt = pendingDownloadPrompt else { return }
        DownloadManager.shared.startDownload(url: prompt.url, customFilename: prompt.filename)
        startedDownloadFilename = prompt.filename
        pendingDownloadPrompt = nil
    }

    func openDownloadsTab() {
        recoverWebViewFromBinaryIfNeeded()
        selectedTab = .downloads
    }

    // MARK: - Notifications & Toast Banner
    private func suppressNotifications(for seconds: TimeInterval, resetWebViewWatcher: Bool = false) {
        let target = Date().addingTimeInterval(seconds)
        if target > suppressNotificationUntil {
            suppressNotificationUntil = target
        }
        if resetWebViewWatcher, let activeWv = webViews[activeWorkspaceId] {
            activeWv.evaluateJavaScript("window.__agBroadcastWatcherCommand ? window.__agBroadcastWatcherCommand('reset') : (window.__agResetWatcher && window.__agResetWatcher('native'));", completionHandler: nil)
        }
    }

    func triggerTestNotification() {
        triggerConversationFinishedNotification(
            title: "Thử Nghiệm Thông Báo Hệ Thống",
            customBody: nil,
            projectName: activeWorkspace?.name,
            sourceWebView: nil,
            isTest: true,
            bypassSettleSuppress: true
        )
    }

    func dismissToast() {
        toastHideTask?.cancel()
        withAnimation(.easeIn(duration: 0.22)) {
            activeToast = nil
        }
    }

    private func showToast(title: String, message: String, symbolName: String = "checkmark.seal.fill", tint: Color = .green) {
        toastHideTask?.cancel()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            activeToast = ToastBannerItem(title: title, message: message, symbolName: symbolName, tintColor: tint)
        }
        toastHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissToast()
        }
    }

    private func triggerConversationFinishedNotification(
        title: String,
        customBody: String? = nil,
        projectName: String? = nil,
        sourceWebView: WKWebView? = nil,
        isTest: Bool = false,
        bypassSettleSuppress: Bool = false
    ) {
        guard notificationsEnabled else { return }

        if !isTest {
            let now = Date()
            if !bypassSettleSuppress && now < suppressNotificationUntil {
                print("[Notification] Suppressed during launch/reload/navigation settle window.")
                return
            }
            if now.timeIntervalSince(lastNotificationFiredAt) < 6.0 {
                print("[Notification] Skipped due to deduplication cooldown.")
                return
            }
            lastNotificationFiredAt = now
        }

        let sourceWs = workspaces.first(where: { webViews[$0.id] == sourceWebView }) ?? activeWorkspace
        let resolvedProjectName: String = {
            if let p = projectName?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
                return p
            }
            if let wsName = sourceWs?.name.trimmingCharacters(in: .whitespacesAndNewlines),
               !wsName.isEmpty, wsName != "Dự Án Antigravity" {
                return wsName
            }
            return sourceWs?.name ?? "Dự Án Antigravity"
        }()

        let cleanBody: String = {
            if let b = customBody?.trimmingCharacters(in: .whitespacesAndNewlines), !b.isEmpty {
                return b
            }
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty && cleanTitle != "Hội thoại Antigravity" && cleanTitle != resolvedProjectName && cleanTitle != "Antigravity" {
                return cleanTitle
            }
            return "Đã hoàn thành phản hồi và tác vụ mới."
        }()

        if !isTest {
            UsageQuotaService.shared.notifyWorkspaceActivityCompleted(workspace: sourceWs, liveUrl: activeLiveWebUrl)
        }

        let isAppActive = UIApplication.shared.applicationState == .active
        if isAppActive {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            AudioServicesPlaySystemSound(1025)
            showToast(
                title: "Dự Án: \(resolvedProjectName)",
                message: cleanBody,
                symbolName: "checkmark.seal.fill",
                tint: .green
            )
        }

        if !isAppActive || isTest {
            let content = UNMutableNotificationContent()
            content.title = "Dự Án: \(resolvedProjectName)"
            content.subtitle = "Đã Hoàn Thành Phản Hồi"
            content.body = cleanBody
            content.sound = .default
            content.badge = isAppActive ? nil : 1
            content.userInfo = ["workspaceId": sourceWs?.id ?? ""]

            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        }
    }

    // MARK: - Background Keep-Alive & Multi-Account Google Persistence
    private func buildEffectiveUrl(for ws: RemoteWorkspace) -> URL? {
        let emailHint = (ws.isAccountExplicitlySelected == true) ? ws.accountEmail : nil
        let targetStr = WorkspaceStore.shared.applySessionIndex(
            ws.sessionIndex,
            accountEmail: emailHint,
            to: ws.url
        )
        return URL(string: targetStr)
            ?? URL(string: targetStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
    }

    private func reloadWebViewPreservingAccount(_ webView: WKWebView, for ws: RemoteWorkspace) {
        if let currentUrl = webView.url,
           let host = currentUrl.host?.lowercased(),
           host.contains("antigravity.google.") {
            let currentIdx = WorkspaceStore.shared.extractSessionIndex(from: currentUrl) ?? "0"
            let desiredIdx = ws.sessionIndex ?? WorkspaceStore.shared.extractSessionIndex(from: URL(string: ws.url) ?? currentUrl) ?? "0"
            if desiredIdx != currentIdx {
                let patched = WorkspaceStore.shared.applySessionIndex(desiredIdx, accountEmail: ws.accountEmail, to: currentUrl.absoluteString)
                if let patchedUrl = URL(string: patched) {
                    isProgrammaticAccountNavigation.insert(ws.id)
                    webView.load(URLRequest(url: patchedUrl))
                    return
                }
            }
        }
        webView.reload()
    }

    private func flushWebViewPersistence() {
        WorkspaceStore.shared.saveWorkspaces(workspaces)
        UserDefaults.standard.synchronize()
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { _ in
            // Forces WebKit daemon to flush pending cookie writes to disk
        }
    }

    private func hasPendingUserAccountSwitch(for wsId: String) -> Bool {
        guard let ts = pendingAccountSwitchTimestamps[wsId] else { return false }
        return Date().timeIntervalSince(ts) < 180.0
    }

    private func handleAccountSwitchIntent(email: String, sessionIndex: String, href: String, for webView: WKWebView?) {
        guard let wv = webView,
              let ws = workspaces.first(where: { webViews[$0.id] == wv }) else { return }
        pendingAccountSwitchTimestamps[ws.id] = Date()
        isProgrammaticAccountNavigation.remove(ws.id)
        hasAttemptedAccountMismatchRecovery.remove(ws.id)
        print("[Account] User switch intent captured (email=\(email), sessionIndex=\(sessionIndex))")
    }

    private func handleAccountStateDetected(email: String, sessionIndex: String?, currentUrl: String, for webView: WKWebView?) {
        guard let wv = webView,
              let idx = workspaces.firstIndex(where: { webViews[$0.id] == wv }) else { return }
        let ws = workspaces[idx]
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlObj = URL(string: currentUrl)
        let host = (urlObj?.host ?? "").lowercased()
        guard host.contains("antigravity.google.") else { return }

        let resolvedIdx: String? = {
            if let u = urlObj, let fromUrl = WorkspaceStore.shared.extractSessionIndex(from: u) {
                return fromUrl
            }
            if let s = sessionIndex?.trimmingCharacters(in: .whitespacesAndNewlines),
               s.range(of: "^[0-9]+$", options: .regularExpression) != nil {
                return s
            }
            return nil
        }()

        let userPendingSwitch = hasPendingUserAccountSwitch(for: ws.id)
        let initialDone = hasCompletedInitialAccountCheck.contains(ws.id)
        let wasProgrammatic = isProgrammaticAccountNavigation.contains(ws.id)

        if !initialDone && !userPendingSwitch {
            if ws.isAccountExplicitlySelected == true,
               let expectedEmail = ws.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines),
               !expectedEmail.isEmpty,
               !cleanEmail.isEmpty,
               cleanEmail.lowercased() != expectedEmail.lowercased() {
                if !hasAttemptedAccountMismatchRecovery.contains(ws.id) {
                    hasAttemptedAccountMismatchRecovery.insert(ws.id)
                    isProgrammaticAccountNavigation.insert(ws.id)
                    print("[Account] Cold-start mismatch: loaded \(cleanEmail), expected \(expectedEmail). Recovering via AccountChooser...")
                    let baseContinue = WorkspaceStore.shared.cleanContinueTargetUrl(from: ws.url)
                    var chooser = URLComponents(string: "https://accounts.google.com/AccountChooser")
                    chooser?.queryItems = [
                        URLQueryItem(name: "continue", value: baseContinue),
                        URLQueryItem(name: "Email", value: expectedEmail)
                    ]
                    if let recoveryUrl = chooser?.url {
                        wv.load(URLRequest(url: recoveryUrl))
                        return
                    }
                }
            }

            isProgrammaticAccountNavigation.remove(ws.id)
            if !cleanEmail.isEmpty {
                hasCompletedInitialAccountCheck.insert(ws.id)
                if ws.isAccountExplicitlySelected == true,
                   let expectedEmail = ws.accountEmail?.lowercased(),
                   cleanEmail.lowercased() == expectedEmail,
                   let newIdx = resolvedIdx, newIdx != ws.sessionIndex {
                    workspaces[idx].sessionIndex = newIdx
                    workspaces[idx].url = WorkspaceStore.shared.applySessionIndex(newIdx, accountEmail: ws.accountEmail, to: workspaces[idx].url)
                    flushWebViewPersistence()
                } else if ws.isAccountExplicitlySelected != true {
                    workspaces[idx].accountEmail = cleanEmail
                    if let newIdx = resolvedIdx { workspaces[idx].sessionIndex = newIdx }
                    WorkspaceStore.shared.saveWorkspaces(workspaces)
                }
            }
            return
        }

        isProgrammaticAccountNavigation.remove(ws.id)
        hasCompletedInitialAccountCheck.insert(ws.id)

        guard !cleanEmail.isEmpty else { return }

        let emailChanged = (ws.accountEmail?.lowercased() != cleanEmail.lowercased())
        let indexChanged = (resolvedIdx != nil && resolvedIdx != ws.sessionIndex)

        if userPendingSwitch || emailChanged || (!wasProgrammatic && indexChanged) {
            pendingAccountSwitchTimestamps.removeValue(forKey: ws.id)
            let targetIdx = resolvedIdx ?? ws.sessionIndex ?? "0"
            workspaces[idx].accountEmail = cleanEmail
            workspaces[idx].sessionIndex = targetIdx
            workspaces[idx].isAccountExplicitlySelected = true
            workspaces[idx].url = WorkspaceStore.shared.applySessionIndex(
                targetIdx,
                accountEmail: cleanEmail,
                to: workspaces[idx].url
            )
            print("[Account] Persisted switched Gmail: \(cleanEmail) (sessionIndex=\(targetIdx))")
            flushWebViewPersistence()
            UsageQuotaService.shared.activeContextDidChange(workspace: activeWorkspace, liveUrl: activeLiveWebUrl, forceRefreshIfVisibleTab: selectedTab)
        }
    }

    func handleAppDidEnterBackground() {
        lastBackgroundDate = Date()

        if let activeWv = webViews[activeWorkspaceId] {
            activeWv.evaluateJavaScript("window.__agReportAccountState && window.__agReportAccountState();", completionHandler: nil)
        }
        flushWebViewPersistence()
        scheduleBackgroundRefresh()

        bgPollTask?.cancel()
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }

        bgTask = UIApplication.shared.beginBackgroundTask(withName: "AntigravityBackgroundKeepAlive") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                print("[Background] Keep-alive task expired by iOS.")
                self.bgPollTask?.cancel()
                if self.bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(self.bgTask)
                    self.bgTask = .invalid
                }
            }
        }

        // Actively nudge completion watchers across all open tabs while iOS keeps background task alive (~25-30s)
        bgPollTask = Task { @MainActor [weak self] in
            for _ in 0..<15 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self = self, UIApplication.shared.applicationState != .active else { return }
                for (_, wv) in self.webViews {
                    wv.evaluateJavaScript("window.__agBroadcastWatcherCommand && window.__agBroadcastWatcherCommand('check');", completionHandler: nil)
                }
            }
        }
    }

    func handleAppWillEnterForeground() {
        let elapsed = Date().timeIntervalSince(lastBackgroundDate)
        print("[Foreground] App will enter foreground. Time away: \(Int(elapsed))s, busy=\(busyWorkspaceIds.count)")

        bgPollTask?.cancel()
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(0, withCompletionHandler: nil)
        } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
        }

        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }

        let wasBusyWhileAway = !busyWorkspaceIds.isEmpty
        dispatchWakeupEventsToAllWebViews()

        if wasBusyWhileAway {
            // Check immediately for tasks that completed while WebKit was suspended, without wiping page!
            for (_, wv) in webViews {
                wv.evaluateJavaScript("window.__agBroadcastWatcherCommand && window.__agBroadcastWatcherCommand('check');", completionHandler: nil)
            }
        } else if autoSyncEnabled && elapsed >= 60.0 {
            suppressNotifications(for: 5.5, resetWebViewWatcher: true)
            wakeUpAndAutoSyncWebViews(timeAway: elapsed)
        } else {
            suppressNotifications(for: 2.0, resetWebViewWatcher: false)
        }

        if elapsed >= 15.0 {
            UsageQuotaService.shared.syncAlongsideWorkspaceIfNeeded(workspace: activeWorkspace, liveUrl: activeLiveWebUrl, delaySeconds: 1.5)
        }
    }

    func handleAppDidBecomeActive() {
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(0, withCompletionHandler: nil)
        } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
        }
        refreshNotificationAuthStatus()
        dispatchWakeupEventsToAllWebViews()
    }

    func handleAppWillTerminate() {
        bgPollTask?.cancel()
        flushWebViewPersistence()
    }

    private func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: WorkspaceEngine.bgRefreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 25)
        try? BGTaskScheduler.shared.submit(request)
    }

    func handleBackgroundRefresh(task: BGAppRefreshTask) {
        scheduleBackgroundRefresh()

        let checkTask = Task { @MainActor [weak self] in
            guard let self = self else {
                task.setTaskCompleted(success: false)
                return
            }
            self.dispatchWakeupEventsToAllWebViews()
            for (_, wv) in self.webViews {
                wv.evaluateJavaScript("window.__agBroadcastWatcherCommand && window.__agBroadcastWatcherCommand('check');", completionHandler: nil)
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            for (_, wv) in self.webViews {
                wv.evaluateJavaScript("window.__agBroadcastWatcherCommand && window.__agBroadcastWatcherCommand('check');", completionHandler: nil)
            }
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            checkTask.cancel()
            task.setTaskCompleted(success: false)
        }
    }

    private func dispatchWakeupEventsToAllWebViews() {
        let jsWakeup = """
        (function() {
            window.dispatchEvent(new Event('online'));
            document.dispatchEvent(new Event('visibilitychange'));
            window.dispatchEvent(new Event('focus'));
        })();
        """
        for (_, wv) in webViews {
            wv.evaluateJavaScript(jsWakeup, completionHandler: nil)
        }
    }

    private func dispatchWakeupEventsToActiveWebView() {
        guard let activeWv = webViews[activeWorkspaceId] else { return }
        let jsWakeup = """
        (function() {
            window.dispatchEvent(new Event('online'));
            document.dispatchEvent(new Event('visibilitychange'));
            window.dispatchEvent(new Event('focus'));
        })();
        """
        activeWv.evaluateJavaScript(jsWakeup, completionHandler: nil)
    }

    private func wakeUpAndAutoSyncWebViews(timeAway: TimeInterval) {
        guard let activeWv = webViews[activeWorkspaceId],
              let activeWs = activeWorkspace else { return }
        print("[Auto-Sync] Returning from background (\(Int(timeAway))s). Auto-syncing active tab...")
        reloadWebViewPreservingAccount(activeWv, for: activeWs)
        dispatchWakeupEventsToActiveWebView()
    }

    // MARK: - WKScriptMessageHandler
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "antigravityUsage" {
            if let body = message.body as? [String: Any],
               let action = body["action"] as? String,
               action == "usageSnapshotDetected" {
                let matchedWs = workspaces.first { webViews[$0.id] == message.webView } ?? activeWorkspace
                UsageQuotaService.shared.ingestRawPayload(body, workspace: matchedWs, source: "live-tab")
            }
            return
        }
        guard message.name == "antigravityNative" else { return }

        if let body = message.body as? [String: Any], let action = body["action"] as? String {
            switch action {
            case "openIpaManager", "openDownloadManager":
                openDownloadsTab()
            case "downloadUrl":
                if let urlStr = body["url"] as? String, let url = URL(string: urlStr) {
                    let filename = body["filename"] as? String
                    DownloadManager.shared.startDownload(url: url, customFilename: filename)
                    openDownloadsTab()
                }
            case "webNotification":
                let title = body["title"] as? String ?? ""
                let notifBody = body["body"] as? String
                if let ws = workspaces.first(where: { webViews[$0.id] == message.webView }) {
                    busyWorkspaceIds.remove(ws.id)
                }
                triggerConversationFinishedNotification(
                    title: title,
                    customBody: notifBody,
                    projectName: nil,
                    sourceWebView: message.webView,
                    isTest: false,
                    bypassSettleSuppress: true
                )
            case "conversationBusyChanged":
                let isBusyFlag = body["busy"] as? Bool ?? false
                if let ws = workspaces.first(where: { webViews[$0.id] == message.webView }) ?? activeWorkspace {
                    if isBusyFlag {
                        busyWorkspaceIds.insert(ws.id)
                    } else {
                        busyWorkspaceIds.remove(ws.id)
                    }
                }
            case "conversationFinished":
                let title = body["title"] as? String ?? ""
                let projectName = body["projectName"] as? String
                let isTest = body["isTest"] as? Bool ?? false
                if let ws = workspaces.first(where: { webViews[$0.id] == message.webView }) {
                    busyWorkspaceIds.remove(ws.id)
                }
                triggerConversationFinishedNotification(
                    title: title,
                    customBody: nil,
                    projectName: projectName,
                    sourceWebView: message.webView,
                    isTest: isTest,
                    bypassSettleSuppress: isTest
                )
            case "openSettings":
                selectedTab = .settings
            case "goHome":
                goHome()
            case "remoteFeedUpdated":
                if message.webView === webViews[activeWorkspaceId] {
                    ingestRemoteFeedPayload(body)
                }
            case "navigationStateChanged":
                syncNavigationState()
            case "accountSwitchIntent":
                let email = body["email"] as? String ?? ""
                let sessionIdx = body["sessionIndex"] as? String ?? ""
                let href = body["href"] as? String ?? ""
                handleAccountSwitchIntent(email: email, sessionIndex: sessionIdx, href: href, for: message.webView)
            case "accountStateDetected":
                let email = body["email"] as? String ?? ""
                let sessionIdx = body["sessionIndex"] as? String
                let currentUrl = body["currentUrl"] as? String ?? ""
                handleAccountStateDetected(email: email, sessionIndex: sessionIdx, currentUrl: currentUrl, for: message.webView)
            default:
                break
            }
        } else if let action = message.body as? String {
            switch action {
            case "openIpaManager", "openDownloadManager":
                openDownloadsTab()
            case "goBack":
                goBack()
            case "goHome":
                goHome()
            case "openSettings":
                selectedTab = .settings
            default:
                break
            }
        }
    }

    private func ingestRemoteFeedPayload(_ body: [String: Any]) {
        let hostName = (body["hostName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isHostOnline = body["isHostOnline"] as? Bool ?? true
        let isInChatView = body["isInChatView"] as? Bool ?? false
        let activeChatTitle = (body["activeChatTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSections = body["sections"] as? [[String: Any]] ?? []

        var parsedSections: [RemoteConversationSection] = []
        for s in rawSections {
            guard let id = s["id"] as? String,
                  let rawTitle = s["title"] as? String,
                  let kind = s["kind"] as? String,
                  let rawItems = s["items"] as? [[String: Any]] else { continue }
            let hasNewBtn = s["hasNewButton"] as? Bool ?? false
            let localizedSectionTitle: String = {
                let lower = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower == "pinned" || lower == "pinned conversations" { return "Đã ghim" }
                if lower == "conversations" { return "Hội thoại" }
                return rawTitle
            }()

            var items: [RemoteConversationItem] = []
            for it in rawItems {
                guard let itemId = it["id"] as? String,
                      let domId = it["domId"] as? String,
                      let title = it["title"] as? String else { continue }
                let rawTime = (it["timeText"] as? String) ?? ""
                let subtitle = (it["subtitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let isBusy = it["isBusy"] as? Bool ?? false
                items.append(RemoteConversationItem(
                    id: itemId,
                    domId: domId,
                    title: title,
                    timeText: RemoteTimeLocalizer.localize(rawTime),
                    subtitle: (subtitle?.isEmpty == false) ? subtitle : nil,
                    isBusy: isBusy,
                    sectionTitle: localizedSectionTitle
                ))
            }

            if !items.isEmpty {
                parsedSections.append(RemoteConversationSection(
                    id: id,
                    title: localizedSectionTitle,
                    kind: kind,
                    hasNewButton: hasNewBtn,
                    items: items
                ))
            }
        }

        let resolvedHost = hostName.isEmpty ? (remoteFeed?.hostName ?? activeWorkspace?.name ?? "Antigravity") : hostName
        let hosts = workspaces.map { $0.name }
        remoteFeed = RemoteFeedSnapshot(
            hostName: resolvedHost,
            isHostOnline: isHostOnline,
            availableHosts: hosts,
            isInChatView: isInChatView,
            activeChatTitle: (activeChatTitle?.isEmpty == false) ? activeChatTitle : nil,
            sections: parsedSections,
            updatedAt: Date()
        )
        remoteRefreshTimeoutTask?.cancel()
        isRefreshingRemoteFeed = false
        if isViewingConversation, let liveTitle = activeChatTitle, !liveTitle.isEmpty {
            activeConversationTitle = liveTitle
        }
    }

    // MARK: - Safari-Style Download Detection
    private func isDownloadableUrl(_ url: URL?) -> (isDownload: Bool, suggestedFilename: String) {
        guard let url = url else { return (false, "") }
        let fullStr = (url.absoluteString.removingPercentEncoding ?? url.absoluteString).lowercased()
        let rawStr = url.absoluteString.lowercased()
        let pathStr = (url.path.removingPercentEncoding ?? url.path).lowercased()

        let extensions = [".ipa", ".zip", ".deb", ".tar", ".gz", ".tgz", ".7z", ".rar", ".dmg", ".pkg", ".pdf", ".apk", ".dylib", ".mobileconfig", ".bin", ".iso"]

        for ext in extensions {
            if pathStr.hasSuffix(ext) || pathStr.contains("\(ext)/") || pathStr.contains("\(ext).") {
                let name = url.lastPathComponent.isEmpty ? "file\(ext)" : url.lastPathComponent
                return (true, name)
            }
        }

        for ext in extensions {
            if fullStr.contains(ext) || rawStr.contains(ext) {
                if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
                    if let filenameItem = items.first(where: { $0.name.lowercased().contains("filename") || $0.name.lowercased().contains("file") })?.value,
                       !filenameItem.isEmpty {
                        return (true, filenameItem)
                    }
                }
                let name = url.lastPathComponent.isEmpty ? "file\(ext)" : url.lastPathComponent
                return (true, name)
            }
        }

        if fullStr.contains("/releases/download/") || rawStr.contains("/releases/download/") {
            let name = url.lastPathComponent.isEmpty ? "release_file" : url.lastPathComponent
            return (true, name)
        }

        if url.scheme == "antigravity" && url.host == "ipa" {
            return (true, "AntigravityMobile.ipa")
        }

        return (false, "")
    }

    private func promptSafariDownload(url: URL, suggestedFilename: String) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let cleanName = (suggestedFilename.removingPercentEncoding ?? suggestedFilename).trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = cleanName.isEmpty ? "tep_tai_ve" : cleanName
        pendingDownloadPrompt = PendingDownloadPrompt(url: url, filename: displayName)
    }

    // MARK: - WKNavigationDelegate & WKUIDelegate
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url {
            let check = isDownloadableUrl(url)
            if check.isDownload {
                decisionHandler(.cancel)
                promptSafariDownload(url: url, suggestedFilename: check.suggestedFilename)
                return
            }

            if navigationAction.targetFrame?.isMainFrame ?? true {
                trackAccountNavigation(url: url, navigationType: navigationAction.navigationType, for: webView)
            }
        }
        decisionHandler(.allow)
    }

    private func trackAccountNavigation(url: URL, navigationType: WKNavigationType, for webView: WKWebView) {
        guard let idx = workspaces.firstIndex(where: { webViews[$0.id] == webView }) else { return }
        let ws = workspaces[idx]
        let host = (url.host ?? "").lowercased()
        let pathLower = url.path.lowercased()

        if host.contains("accounts.google.") && (pathLower.contains("/logout") || pathLower.contains("/signout")) {
            workspaces[idx].accountEmail = nil
            workspaces[idx].sessionIndex = nil
            workspaces[idx].isAccountExplicitlySelected = false
            workspaces[idx].url = WorkspaceStore.shared.applySessionIndex("0", accountEmail: nil, clearEmail: true, to: ws.url)
            pendingAccountSwitchTimestamps.removeValue(forKey: ws.id)
            isProgrammaticAccountNavigation.remove(ws.id)
            hasCompletedInitialAccountCheck.insert(ws.id)
            flushWebViewPersistence()
            print("[Account] Signed out; cleared saved account binding.")
            return
        }

        if navigationType == .linkActivated {
            isProgrammaticAccountNavigation.remove(ws.id)
        }

        let isProgrammatic = isProgrammaticAccountNavigation.contains(ws.id)
        if host.contains("accounts.google.") {
            if !isProgrammatic {
                pendingAccountSwitchTimestamps[ws.id] = Date()
                hasAttemptedAccountMismatchRecovery.remove(ws.id)
            }
            return
        }

        if host.contains("antigravity.google.") {
            if let navIdx = WorkspaceStore.shared.extractSessionIndex(from: url) {
                let initialDone = hasCompletedInitialAccountCheck.contains(ws.id)
                let pending = hasPendingUserAccountSwitch(for: ws.id)
                if !isProgrammatic && (initialDone || pending || navigationType == .linkActivated || navIdx != ws.sessionIndex) {
                    pendingAccountSwitchTimestamps[ws.id] = Date()
                    workspaces[idx].sessionIndex = navIdx
                    workspaces[idx].isAccountExplicitlySelected = true
                    workspaces[idx].url = WorkspaceStore.shared.applySessionIndex(
                        navIdx,
                        accountEmail: workspaces[idx].accountEmail,
                        to: workspaces[idx].url
                    )
                    WorkspaceStore.shared.saveWorkspaces(workspaces)
                    print("[Account] Captured session index /\(navIdx)/ from navigation.")
                }
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let resp = navigationResponse.response
        let url = resp.url

        if let url = url {
            let check = isDownloadableUrl(url)
            if check.isDownload {
                decisionHandler(.cancel)
                let name = resp.suggestedFilename ?? check.suggestedFilename
                promptSafariDownload(url: url, suggestedFilename: name)
                return
            }
        }

        var contentDispositionFilename: String?
        if let httpResponse = resp as? HTTPURLResponse {
            if let disposition = httpResponse.allHeaderFields.first(where: { ($0.key as? String)?.lowercased() == "content-disposition" })?.value as? String {
                let lowerDisp = disposition.lowercased()
                if lowerDisp.contains("attachment") || lowerDisp.contains(".ipa") || lowerDisp.contains(".zip") || lowerDisp.contains(".deb") {
                    if let fnRange = disposition.range(of: "filename=", options: .caseInsensitive) {
                        var fn = String(disposition[fnRange.upperBound...])
                        if let semiIdx = fn.firstIndex(of: ";") {
                            fn = String(fn[..<semiIdx])
                        }
                        fn = fn.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                        if !fn.isEmpty {
                            contentDispositionFilename = fn.removingPercentEncoding ?? fn
                        }
                    }
                    decisionHandler(.cancel)
                    if let downloadUrl = url {
                        let finalName = contentDispositionFilename ?? resp.suggestedFilename ?? "download_file"
                        promptSafariDownload(url: downloadUrl, suggestedFilename: finalName)
                    }
                    return
                }
            }
        }

        let mime = (resp.mimeType ?? "").lowercased()
        let binaryMimes = [
            "application/octet-stream",
            "binary/octet-stream",
            "application/x-itunes-ipa",
            "application/zip",
            "application/x-zip-compressed",
            "application/x-zip",
            "application/x-debian-package",
            "application/vnd.android.package-archive",
            "application/x-apple-diskimage",
            "application/x-tar",
            "application/x-bzip",
            "application/x-bzip2",
            "application/x-7z-compressed",
            "application/x-compressed",
            "application/download"
        ]

        if binaryMimes.contains(mime) || (!navigationResponse.canShowMIMEType && mime != "application/pdf") {
            decisionHandler(.cancel)
            if let downloadUrl = url {
                let name = contentDispositionFilename ?? resp.suggestedFilename ?? "download_file"
                promptSafariDownload(url: downloadUrl, suggestedFilename: name)
            }
            return
        }

        if let httpResponse = resp as? HTTPURLResponse, httpResponse.statusCode == 403 {
            showAccessDeniedAlert = true
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        suppressNotifications(for: 4.5, resetWebViewWatcher: false)
        webView.evaluateJavaScript("window.__agResetWatcher && window.__agResetWatcher('didFinish');", completionHandler: nil)
        webView.evaluateJavaScript("window.__agReportAccountState && window.__agReportAccountState();", completionHandler: nil)
        syncNavigationState()

        webView.evaluateJavaScript("document.body ? document.body.innerText.substring(0, 10) : ''") { [weak self, weak webView] result, _ in
            Task { @MainActor [weak self, weak webView] in
                guard let self = self, let wv = webView else { return }
                if let prefix = result as? String, prefix.hasPrefix("PK") {
                    if let badUrl = wv.url {
                        self.promptSafariDownload(url: badUrl, suggestedFilename: badUrl.lastPathComponent)
                    }
                    if wv.canGoBack {
                        wv.goBack()
                    } else if let ws = self.workspaces.first(where: { self.webViews[$0.id] == wv }),
                              let safeUrl = self.buildEffectiveUrl(for: ws) {
                        wv.load(URLRequest(url: safeUrl))
                    }
                }
            }
        }

        if currentZoom != 1.0 {
            applyZoom(currentZoom, to: webView)
        }

        if webView === webViews[activeWorkspaceId],
           let host = webView.url?.host?.lowercased(),
           host.contains("antigravity.google.") {
            isOnGoogleAuthPage = false
            webView.evaluateJavaScript("window.__agBroadcastRemoteCommand && window.__agBroadcastRemoteCommand({type:'refresh', clickWebRefresh:false});", completionHandler: nil)
            UsageQuotaService.shared.syncAlongsideWorkspaceIfNeeded(workspace: activeWorkspace, liveUrl: webView.url, delaySeconds: 1.8)
        } else if webView === webViews[activeWorkspaceId],
                  let host = webView.url?.host?.lowercased(),
                  host.contains("accounts.google.") {
            isOnGoogleAuthPage = true
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        print("[WKWebView] didFailProvisionalNavigation: \(error.localizedDescription)")
        syncNavigationState()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("[WKWebView] didFail: \(error.localizedDescription)")
        syncNavigationState()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            let check = isDownloadableUrl(url)
            if check.isDownload {
                promptSafariDownload(url: url, suggestedFilename: check.suggestedFilename)
                return nil
            }
        }
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
