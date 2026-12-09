import Foundation
import SwiftUI
import UIKit
@preconcurrency import WebKit

// MARK: - Quota Data Models
struct UsageLimitMetric: Codable, Identifiable, Equatable {
    var id: String { label.lowercased() }
    var label: String
    var percentLeft: Int
    var resetText: String?
}

struct UsageModelGroup: Codable, Identifiable, Equatable {
    var id: String { name.lowercased() }
    var name: String
    var metrics: [UsageLimitMetric]
}

struct UsageQuotaSnapshot: Codable, Identifiable, Equatable {
    var id: String { "\(accountKey)_\(Int(fetchedAt.timeIntervalSince1970))" }
    var accountKey: String
    var accountEmail: String?
    var sessionIndex: String?
    var workspaceName: String?
    var planName: String?
    var planSubtitle: String?
    var upgradeLabel: String?
    var groups: [UsageModelGroup]
    var fetchedAt: Date
    var source: String
}

enum UsageSyncState: Equatable {
    case idle
    case loading(String)
    case loaded
    case loginRequired(String)
    case error(String)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

// MARK: - Weak WKScriptMessageHandler Proxy for Usage Service
private final class WeakUsageScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Persistent Off-Screen Host VC (Keeps probe WebView in active Window across all tabs)
final class UsageProbeHostController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
    }

    func attachProbeWebView(_ webView: WKWebView) {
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

struct QuotaProbeHostView: UIViewControllerRepresentable {
    let controller: UsageProbeHostController

    func makeUIViewController(context: Context) -> UsageProbeHostController {
        controller
    }

    func updateUIViewController(_ uiViewController: UsageProbeHostController, context: Context) {}
}

// MARK: - Interactive Live Web Usage Sheet (Fallback if Login or Manual Check Needed)
struct InteractiveUsageSheetView: UIViewControllerRepresentable {
    let targetUrl: URL
    let workspace: RemoteWorkspace?

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = InteractiveUsageWebViewController(targetUrl: targetUrl, workspace: workspace)
        let nav = UINavigationController(rootViewController: vc)
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}

private final class InteractiveUsageWebViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private let targetUrl: URL
    private let workspace: RemoteWorkspace?
    private var webView: WKWebView!

    init(targetUrl: URL, workspace: RemoteWorkspace?) {
        self.targetUrl = targetUrl
        self.workspace = workspace
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Bảng Usage Trực Tiếp"
        view.backgroundColor = .systemBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Đóng",
            style: .plain,
            target: self,
            action: #selector(handleDismiss)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(handleReload)
        )

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.allowsInlineMediaPlayback = true
        let proxy = WeakUsageScriptMessageHandler(delegate: self)
        config.userContentController.add(proxy, name: "antigravityUsage")

        let script = WKUserScript(
            source: UsageQuotaService.shared.buildProbeJavaScript(autoNavigate: true),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(script)

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.navigationDelegate = self
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        webView.load(URLRequest(url: targetUrl))
    }

    @objc private func handleDismiss() {
        dismiss(animated: true)
    }

    @objc private func handleReload() {
        webView.reload()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("window.__agRunUsageProbe && window.__agRunUsageProbe(true);", completionHandler: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "antigravityUsage",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        if action == "usageSnapshotDetected" {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                UsageQuotaService.shared.ingestRawPayload(body, workspace: self.workspace, source: "interactive")
            }
        }
    }
}

// MARK: - Usage Quota Service
@MainActor
final class UsageQuotaService: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let shared = UsageQuotaService()

    let probeHostController = UsageProbeHostController()

    @Published private(set) var currentSnapshot: UsageQuotaSnapshot?
    @Published private(set) var syncState: UsageSyncState = .idle
    @Published private(set) var lastStatusNote: String?

    private var probeWebView: WKWebView?
    private var cachedSnapshots: [String: UsageQuotaSnapshot] = [:]
    private var activeFetchWorkspace: RemoteWorkspace?
    private var hasAttemptedAccountMismatchRecovery = false
    private var timeoutTask: Task<Void, Never>?
    private var refreshContinuations: [CheckedContinuation<Void, Never>] = []

    private let cacheStorageKey = "ag_usage_quota_snapshots_v1"
    private let staleThresholdSeconds: TimeInterval = 45.0

    private override init() {
        super.init()
        loadCache()
    }

    // MARK: - Account Key & Cache
    private func accountKey(for workspace: RemoteWorkspace?) -> String {
        if let email = workspace?.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !email.isEmpty {
            return "email:\(email)"
        }
        if let sIdx = workspace?.sessionIndex?.trimmingCharacters(in: .whitespacesAndNewlines), !sIdx.isEmpty {
            return "u:\(sIdx)"
        }
        if let wsId = workspace?.id, !wsId.isEmpty {
            return "ws:\(wsId)"
        }
        return "default"
    }

    private func loadCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheStorageKey),
              let dict = try? JSONDecoder().decode([String: UsageQuotaSnapshot].self, from: data) else { return }
        self.cachedSnapshots = dict
    }

    private func saveCache() {
        if let data = try? JSONEncoder().encode(cachedSnapshots) {
            UserDefaults.standard.set(data, forKey: cacheStorageKey)
        }
    }

    func effectiveProbeUrl(for workspace: RemoteWorkspace?) -> URL {
        let fallback = URL(string: "https://antigravity.google.com")!
        guard let ws = workspace else { return fallback }

        let baseRoot: String = {
            if let urlObj = URL(string: ws.url),
               let scheme = urlObj.scheme,
               let host = urlObj.host,
               host.lowercased().contains("antigravity.google.") {
                return "\(scheme)://\(host)/"
            }
            return "https://antigravity.google.com/"
        }()

        let emailHint = (ws.isAccountExplicitlySelected == true) ? ws.accountEmail : nil
        let effective = WorkspaceStore.shared.applySessionIndex(ws.sessionIndex, accountEmail: emailHint, to: baseRoot)
        return URL(string: effective) ?? fallback
    }

    // MARK: - Public Lifecycle Triggers
    func activeContextDidChange(workspace: RemoteWorkspace?, forceRefreshIfVisibleTab: AppTab) {
        let key = accountKey(for: workspace)
        currentSnapshot = cachedSnapshots[key]
        if forceRefreshIfVisibleTab == .usage {
            onUsageTabSelected(workspace: workspace)
        } else if currentSnapshot != nil {
            syncState = .loaded
        }
    }

    func onUsageTabSelected(workspace: RemoteWorkspace?) {
        let key = accountKey(for: workspace)
        let cached = cachedSnapshots[key]
        currentSnapshot = cached

        if syncState.isLoading {
            return
        }

        if let snap = cached {
            syncState = .loaded
            let age = Date().timeIntervalSince(snap.fetchedAt)
            if age < staleThresholdSeconds {
                return
            }
        }

        refreshUsage(workspace: workspace, forceReload: true)
    }

    func refreshUsageAsync(workspace: RemoteWorkspace?) async {
        await withCheckedContinuation { continuation in
            refreshContinuations.append(continuation)
            if !syncState.isLoading {
                refreshUsage(workspace: workspace, forceReload: true)
            }
        }
    }

    func refreshUsage(workspace: RemoteWorkspace?, forceReload: Bool = true) {
        activeFetchWorkspace = workspace
        hasAttemptedAccountMismatchRecovery = false
        let key = accountKey(for: workspace)
        if let cached = cachedSnapshots[key] {
            currentSnapshot = cached
        }

        syncState = .loading("Đang kết nối phiên Antigravity nền...")
        lastStatusNote = nil
        scheduleFetchTimeout()

        let wv = ensureProbeWebView()
        let url = effectiveProbeUrl(for: workspace)

        if forceReload || wv.url == nil {
            wv.load(URLRequest(url: url))
        } else {
            syncState = .loading("Đang mở bảng Usage tự động...")
            wv.evaluateJavaScript("window.__agRunUsageProbe && window.__agRunUsageProbe(true);", completionHandler: nil)
        }
    }

    private func completePendingContinuations() {
        let items = refreshContinuations
        refreshContinuations.removeAll()
        for c in items {
            c.resume()
        }
    }

    private func scheduleFetchTimeout() {
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            if self.syncState.isLoading {
                self.syncState = .error("Chưa tự động mở được bảng Usage (hết thời gian chờ). Bạn có thể thử lại hoặc mở bảng gốc để đồng bộ một lần.")
                self.completePendingContinuations()
            }
        }
    }

    // MARK: - Ingest Parsed Payload (from Probe or Live Workspace Tab)
    func ingestRawPayload(_ body: [String: Any], workspace: RemoteWorkspace?, source: String) {
        let detectedEmail = (body["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedSessionIdx = (body["sessionIndex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check expected Gmail account when running background probe
        if source == "probe",
           let ws = workspace ?? activeFetchWorkspace,
           ws.isAccountExplicitlySelected == true,
           let expectedEmail = ws.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines),
           !expectedEmail.isEmpty,
           let actualEmail = detectedEmail,
           !actualEmail.isEmpty,
           actualEmail.lowercased() != expectedEmail.lowercased() {
            if !hasAttemptedAccountMismatchRecovery, let wv = probeWebView {
                hasAttemptedAccountMismatchRecovery = true
                syncState = .loading("Đang đồng bộ đúng tài khoản \(expectedEmail)...")
                let baseContinue = WorkspaceStore.shared.cleanContinueTargetUrl(from: effectiveProbeUrl(for: ws).absoluteString)
                var chooser = URLComponents(string: "https://accounts.google.com/AccountChooser")
                chooser?.queryItems = [
                    URLQueryItem(name: "continue", value: baseContinue),
                    URLQueryItem(name: "Email", value: expectedEmail)
                ]
                if let recUrl = chooser?.url {
                    wv.load(URLRequest(url: recUrl))
                    return
                }
            }
        }

        guard let snapshotDict = body["snapshot"] as? [String: Any],
              let rawGroups = snapshotDict["groups"] as? [[String: Any]] else {
            return
        }

        var parsedGroups: [UsageModelGroup] = []
        for g in rawGroups {
            guard let gName = g["name"] as? String,
                  let rawMetrics = g["metrics"] as? [[String: Any]] else { continue }
            var metrics: [UsageLimitMetric] = []
            for m in rawMetrics {
                guard let label = m["label"] as? String else { continue }
                let percent: Int = {
                    if let n = m["percentLeft"] as? Int { return n }
                    if let d = m["percentLeft"] as? Double { return Int(d.rounded()) }
                    return 0
                }()
                let reset = (m["resetText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                metrics.append(UsageLimitMetric(
                    label: label,
                    percentLeft: max(0, min(100, percent)),
                    resetText: (reset?.isEmpty == false) ? reset : nil
                ))
            }
            if !metrics.isEmpty {
                parsedGroups.append(UsageModelGroup(name: gName, metrics: metrics))
            }
        }

        guard !parsedGroups.isEmpty else { return }

        let targetWs = workspace ?? activeFetchWorkspace
        let resolvedEmail = (detectedEmail?.isEmpty == false) ? detectedEmail : targetWs?.accountEmail
        let resolvedSessionIdx = (detectedSessionIdx?.isEmpty == false) ? detectedSessionIdx : targetWs?.sessionIndex

        var resolvedKey = accountKey(for: targetWs)
        if let actual = resolvedEmail?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !actual.isEmpty {
            resolvedKey = "email:\(actual)"
        }

        let planName = (snapshotDict["planName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let planSubtitle = (snapshotDict["planSubtitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let upgradeLabel = (snapshotDict["upgradeLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        let snapshot = UsageQuotaSnapshot(
            accountKey: resolvedKey,
            accountEmail: resolvedEmail,
            sessionIndex: resolvedSessionIdx,
            workspaceName: targetWs?.name,
            planName: (planName?.isEmpty == false) ? planName : nil,
            planSubtitle: (planSubtitle?.isEmpty == false) ? planSubtitle : nil,
            upgradeLabel: (upgradeLabel?.isEmpty == false) ? upgradeLabel : nil,
            groups: parsedGroups,
            fetchedAt: Date(),
            source: source
        )

        cachedSnapshots[resolvedKey] = snapshot
        if let targetWs {
            let wsFallbackKey = accountKey(for: targetWs)
            cachedSnapshots[wsFallbackKey] = snapshot
        }
        saveCache()

        timeoutTask?.cancel()
        currentSnapshot = snapshot
        syncState = .loaded
        lastStatusNote = nil
        completePendingContinuations()
    }

    // MARK: - Background Probe WebView Setup
    private func ensureProbeWebView() -> WKWebView {
        if let existing = probeWebView {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let proxy = WeakUsageScriptMessageHandler(delegate: self)
        config.userContentController.add(proxy, name: "antigravityUsage")

        let script = WKUserScript(
            source: buildProbeJavaScript(autoNavigate: true),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(script)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isUserInteractionEnabled = false

        probeHostController.attachProbeWebView(webView)
        self.probeWebView = webView
        return webView
    }

    // MARK: - WKNavigationDelegate & WKScriptMessageHandler
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        syncState = .loading("Đang tìm và mở mục Usage...")
        webView.evaluateJavaScript("window.__agRunUsageProbe && window.__agRunUsageProbe(true);", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        timeoutTask?.cancel()
        syncState = .error("Không thể tải dữ liệu hạn mức: \(error.localizedDescription)")
        completePendingContinuations()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        timeoutTask?.cancel()
        syncState = .error("Tải trang hạn mức gián đoạn: \(error.localizedDescription)")
        completePendingContinuations()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "antigravityUsage",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "usageSnapshotDetected":
            ingestRawPayload(body, workspace: activeFetchWorkspace, source: "probe")
        case "usageProgress":
            if let text = body["message"] as? String, syncState.isLoading {
                syncState = .loading(text)
            }
        case "usageLoginRequired":
            timeoutTask?.cancel()
            syncState = .loginRequired("Phiên Google chưa đăng nhập hoặc cần xác nhận tài khoản.")
            completePendingContinuations()
        case "usageProbeFailed":
            timeoutTask?.cancel()
            let msg = body["message"] as? String ?? "Chưa tìm thấy bảng Usage trên giao diện web."
            syncState = .error(msg)
            completePendingContinuations()
        default:
            break
        }
    }

    // MARK: - Automated & Passive Usage Extractor JS
    func buildProbeJavaScript(autoNavigate: Bool) -> String {
        let autoFlag = autoNavigate ? "true" : "false"
        return """
        (function() {
            if (window.__agUsageProbeInstalled) return;
            window.__agUsageProbeInstalled = true;

            function postMsg(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityUsage) {
                        window.webkit.messageHandlers.antigravityUsage.postMessage(payload);
                    }
                } catch(e) {}
            }

            function readAccount() {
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

            function isVisible(el) {
                if (!el || !el.isConnected) return false;
                const rect = el.getBoundingClientRect();
                if (rect.width <= 0 || rect.height <= 0) return false;
                const style = window.getComputedStyle(el);
                return style.display !== 'none' && style.visibility !== 'hidden' && parseFloat(style.opacity || '1') > 0.05;
            }

            function simulateTap(el) {
                if (!el) return;
                try {
                    el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, cancelable: true, view: window }));
                    el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, view: window }));
                    el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, cancelable: true, view: window }));
                    el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, view: window }));
                    el.click();
                } catch(e) {
                    try { el.click(); } catch(_) {}
                }
            }

            function findUsageContainer() {
                // 1. Prefer open dialogs / drawers / bottom sheets containing quota lines
                const dialogs = document.querySelectorAll('[role="dialog"], [aria-modal="true"], dialog');
                for (let i = dialogs.length - 1; i >= 0; i--) {
                    const d = dialogs[i];
                    if (!isVisible(d)) continue;
                    const txt = d.innerText || '';
                    if (/\\d+\\s*%\\s*left/i.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude)/i.test(txt)) {
                        return d;
                    }
                }

                // 2. Fallback: find tightest non-editor ancestor holding Usage + limit rows
                const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, null);
                let anchorEl = null;
                let node;
                while ((node = walker.nextNode())) {
                    const v = (node.nodeValue || '').trim();
                    if (!v) continue;
                    if (/^(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude\\s+and\\s+gpt)/i.test(v)) {
                        const parent = node.parentElement;
                        if (parent && isVisible(parent) && !parent.closest('textarea, [contenteditable="true"], pre, code')) {
                            anchorEl = parent;
                            break;
                        }
                    }
                }
                if (!anchorEl) return null;

                let cur = anchorEl;
                let best = null;
                while (cur && cur !== document.body && cur !== document.documentElement) {
                    const txt = cur.innerText || '';
                    if (/\\d+\\s*%\\s*left/i.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude)/i.test(txt)) {
                        best = cur;
                        if (txt.length <= 2000 && /(usage|gemini|claude)/i.test(txt)) {
                            const rect = cur.getBoundingClientRect();
                            if (rect.height >= 120) {
                                return cur;
                            }
                        }
                    }
                    cur = cur.parentElement;
                }
                return best;
            }

            function parseVisualLines(container) {
                const pieces = [];
                const walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, null);
                let node;
                while ((node = walker.nextNode())) {
                    const text = (node.nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!text) continue;
                    const parent = node.parentElement;
                    if (!parent || !isVisible(parent)) continue;
                    try {
                        const range = document.createRange();
                        range.selectNodeContents(node);
                        const rect = range.getBoundingClientRect();
                        if (rect.width <= 0 || rect.height <= 0) continue;
                        const style = window.getComputedStyle(parent);
                        pieces.push({
                            text: text,
                            top: rect.top,
                            left: rect.left,
                            fontSize: parseFloat(style.fontSize || '14') || 14
                        });
                    } catch(e) {}
                }

                if (pieces.length === 0) {
                    return (container.innerText || '').split(/\\r?\\n/).map(function(s) {
                        return { chunks: [s.trim()], maxFont: 14 };
                    }).filter(function(r) { return r.chunks[0].length > 0; });
                }

                pieces.sort(function(a, b) {
                    if (Math.abs(a.top - b.top) > 12) return a.top - b.top;
                    return a.left - b.left;
                });

                const rows = [];
                for (let i = 0; i < pieces.length; i++) {
                    const p = pieces[i];
                    if (rows.length === 0 || Math.abs(p.top - rows[rows.length - 1].anchorTop) > 14) {
                        rows.push({ anchorTop: p.top, items: [p] });
                    } else {
                        rows[rows.length - 1].items.push(p);
                    }
                }

                return rows.map(function(r) {
                    r.items.sort(function(a, b) { return a.left - b.left; });
                    let maxFont = 14;
                    const chunks = r.items.map(function(it) {
                        if (it.fontSize > maxFont) maxFont = it.fontSize;
                        return it.text;
                    });
                    return { chunks: chunks, maxFont: maxFont };
                });
            }

            function extractUsageSnapshot() {
                const container = findUsageContainer();
                if (!container) return null;

                const lines = parseVisualLines(container);
                const groups = [];
                let currentGroup = null;
                let lastMetric = null;
                let pendingLabelMetric = null;
                let planName = '';
                let planSubtitle = '';
                let upgradeLabel = '';

                function ensureGroup(name) {
                    if (!currentGroup) {
                        currentGroup = { name: name, metrics: [] };
                        groups.push(currentGroup);
                    }
                    return currentGroup;
                }

                for (let i = 0; i < lines.length; i++) {
                    const chunks = lines[i].chunks;
                    const joined = chunks.join(' ').trim();
                    if (!joined) continue;

                    const lower = joined.toLowerCase();
                    if (lower === 'usage' || lower === '<' || lower === 'close' || lower === 'done') {
                        continue;
                    }

                    // Extract plan block info
                    if (/\\bupgrade\\s+to\\b/i.test(joined)) {
                        const filtered = [];
                        for (let c = 0; c < chunks.length; c++) {
                            if (/upgrade\\s+to/i.test(chunks[c])) {
                                upgradeLabel = chunks[c];
                            } else {
                                filtered.push(chunks[c]);
                            }
                        }
                        if (filtered.length > 0 && !planName) {
                            planName = filtered.join(' ');
                        }
                        continue;
                    }

                    if (/^google\\s+(ai|one)\\b/i.test(joined) || /^(ai\\s+pro|ai\\s+ultra|ai\\s+plus|free\\s+plan)$/i.test(joined)) {
                        planName = joined;
                        continue;
                    }

                    if (/^higher\\s+limits\\b/i.test(joined)) {
                        planSubtitle = joined;
                        continue;
                    }

                    // Reset countdown line
                    if (/^resets?\\s+in\\b/i.test(joined)) {
                        if (lastMetric && !lastMetric.resetText) {
                            lastMetric.resetText = joined;
                        } else if (pendingLabelMetric && !pendingLabelMetric.resetText) {
                            pendingLabelMetric.resetText = joined;
                        }
                        continue;
                    }

                    // Check percentage match on row
                    const pctMatch = joined.match(/(\\d{1,3})\\s*%\\s*(?:left|remaining|còn)?/i);
                    const hasLimitWord = /\\b(?:weekly|daily|monthly|hourly|\\d+h)\\s+limit\\b|\\blimit\\b/i.test(joined);

                    if (pctMatch && hasLimitWord) {
                        const pctVal = parseInt(pctMatch[1], 10);
                        let label = '';
                        for (let c = 0; c < chunks.length; c++) {
                            if (!/\\d{1,3}\\s*%/.test(chunks[c])) {
                                label += (label ? ' ' : '') + chunks[c];
                            }
                        }
                        label = label.trim() || 'Quota limit';
                        const grp = ensureGroup('Antigravity Quota');
                        const metric = { label: label, percentLeft: pctVal, resetText: null };
                        grp.metrics.push(metric);
                        lastMetric = metric;
                        pendingLabelMetric = null;
                        continue;
                    }

                    if (hasLimitWord && !pctMatch) {
                        const grp = ensureGroup('Antigravity Quota');
                        const metric = { label: joined, percentLeft: -1, resetText: null };
                        pendingLabelMetric = metric;
                        lastMetric = metric;
                        continue;
                    }

                    if (pctMatch && pendingLabelMetric && pendingLabelMetric.percentLeft < 0) {
                        pendingLabelMetric.percentLeft = parseInt(pctMatch[1], 10);
                        ensureGroup('Antigravity Quota').metrics.push(pendingLabelMetric);
                        pendingLabelMetric = null;
                        continue;
                    }

                    // Group title candidate (e.g. "Gemini Models", "Claude and GPT models")
                    if (!pctMatch && joined.length >= 3 && joined.length <= 48 && !/^resets?/i.test(joined)) {
                        if (pendingLabelMetric && pendingLabelMetric.percentLeft < 0) {
                            pendingLabelMetric = null;
                        }
                        currentGroup = { name: joined, metrics: [] };
                        groups.push(currentGroup);
                    }
                }

                const cleanGroups = groups.filter(function(g) {
                    g.metrics = g.metrics.filter(function(m) { return m.percentLeft >= 0 && m.percentLeft <= 100; });
                    return g.metrics.length > 0;
                });

                if (cleanGroups.length === 0) return null;

                return {
                    groups: cleanGroups,
                    planName: planName || null,
                    planSubtitle: planSubtitle || null,
                    upgradeLabel: upgradeLabel || null
                };
            }

            // Detect whether < Usage header / sheet is already open (even while metrics load)
            function isUsageViewHeadingVisible() {
                const dialogs = document.querySelectorAll('[role="dialog"], [aria-modal="true"], dialog');
                for (let i = 0; i < dialogs.length; i++) {
                    const d = dialogs[i];
                    if (!isVisible(d)) continue;
                    const t = (d.innerText || '').trim();
                    if (/^usage\\b/i.test(t) || /\\nusage\\n/i.test(t)) {
                        if (!/(customizations|theme|language|dark mode|sign out)/i.test(t)) {
                            return true;
                        }
                    }
                }
                return false;
            }

            function findUsageButtonElement() {
                const candidates = document.querySelectorAll('button, [role="button"], [role="menuitem"], [role="listitem"], a, div[tabindex], span');
                for (let i = candidates.length - 1; i >= 0; i--) {
                    const el = candidates[i];
                    if (!isVisible(el)) continue;
                    const t = (el.innerText || '').replace(/\\s+/g, ' ').trim();
                    const aria = (el.getAttribute('aria-label') || '').trim();
                    if (/^usage(\\s|>|$)/i.test(t) || /^hạn\\s*mức$/i.test(t) || /^usage$/i.test(aria)) {
                        const rect = el.getBoundingClientRect();
                        if (rect.width >= 30 && rect.height >= 20 && rect.height <= 90) {
                            return el.closest('button, [role="button"], [role="menuitem"], a, li') || el;
                        }
                    }
                }
                return null;
            }

            function findSettingsButtonCandidates() {
                const scored = [];
                const seen = new Set();
                const all = document.querySelectorAll('button, [role="button"], a');

                for (let i = 0; i < all.length; i++) {
                    const el = all[i];
                    if (!isVisible(el) || seen.has(el)) continue;
                    seen.add(el);

                    if (el.closest && el.closest('.boqOnegoogleliteOgbOneGoogleBar, #gb')) continue;

                    const rect = el.getBoundingClientRect();
                    if (rect.top < 0 || rect.top > 150) continue;

                    const aria = (el.getAttribute('aria-label') || '').trim();
                    const title = (el.getAttribute('title') || el.getAttribute('data-tooltip') || '').trim();
                    const testId = (el.getAttribute('data-testid') || '').trim();
                    const inner = (el.innerText || '').trim().toLowerCase();
                    const svgTitleEl = el.querySelector('svg title');
                    const svgTitle = svgTitleEl ? (svgTitleEl.textContent || '') : '';
                    const combined = (aria + ' ' + title + ' ' + testId + ' ' + svgTitle + ' ' + inner).toLowerCase();

                    if (/search|tìm|refresh|reload|tải lại|feedback|phản hồi|back|close|đóng|sign\\s*out|google\\s*account/i.test(combined)) {
                        continue;
                    }

                    if (/setting|cài đặt|preferences|quota|usage/i.test(combined)) {
                        scored.push({ el: el, score: 100, left: rect.left });
                        continue;
                    }

                    if (rect.width >= 20 && rect.width <= 64 && rect.height >= 20 && rect.height <= 64 && el.querySelector('svg')) {
                        const pathCount = el.querySelectorAll('svg path, svg circle').length;
                        const svgHtml = (el.querySelector('svg').innerHTML || '');
                        const looksGear = pathCount >= 2 && svgHtml.length >= 100;
                        scored.push({ el: el, score: looksGear ? 40 : 10, left: rect.left });
                    }
                }

                // Order: explicit match first, then gear-like SVGs in left-to-right header positions near search/reload
                scored.sort(function(a, b) {
                    if (b.score !== a.score) return b.score - a.score;
                    return a.left - b.left;
                });

                return scored.map(function(s) { return s.el; });
            }

            let probeActive = false;
            let probeTimer = null;
            let clickedUsageAt = 0;
            let clickedSettingsAt = 0;
            let triedCandidateIndex = 0;
            let lastEmittedHash = '';

            function emitIfSnapshotReady(force) {
                const snap = extractUsageSnapshot();
                if (!snap) return false;
                const acct = readAccount();
                const hash = JSON.stringify(snap) + '|' + acct.email + '|' + acct.sessionIndex;
                if (!force && hash === lastEmittedHash) return true;
                lastEmittedHash = hash;
                postMsg({
                    action: 'usageSnapshotDetected',
                    email: acct.email,
                    sessionIndex: acct.sessionIndex,
                    snapshot: snap
                });
                stopProbe();
                return true;
            }

            function stopProbe() {
                probeActive = false;
                if (probeTimer) {
                    clearInterval(probeTimer);
                    probeTimer = null;
                }
            }

            function probeTick() {
                if (!probeActive) return;

                const host = (window.location.hostname || '').toLowerCase();
                if (host.indexOf('accounts.google.') !== -1) {
                    postMsg({ action: 'usageLoginRequired' });
                    stopProbe();
                    return;
                }

                if (emitIfSnapshotReady(false)) {
                    return;
                }

                const now = Date.now();

                // Wait patiently while Usage page is hydrating after tapping Usage row
                if (clickedUsageAt > 0 && (now - clickedUsageAt) < 4200) {
                    return;
                }

                // Step A: Look for visible Usage button inside open Settings sheet BEFORE heading check
                const usageBtn = findUsageButtonElement();
                if (usageBtn) {
                    clickedUsageAt = now;
                    postMsg({ action: 'usageProgress', message: 'Đang mở chi tiết Usage...' });
                    simulateTap(usageBtn);
                    return;
                }

                if (isUsageViewHeadingVisible()) {
                    postMsg({ action: 'usageProgress', message: 'Đang đọc dữ liệu từ bảng Usage...' });
                    return;
                }

                // Step B: If we recently tapped a Settings candidate, allow sheet animation 1300ms
                if (clickedSettingsAt > 0 && (now - clickedSettingsAt) < 1300) {
                    return;
                }

                // Wait until Antigravity shell has rendered buttons
                const candidates = findSettingsButtonCandidates();
                if (candidates.length === 0) {
                    return;
                }

                if (clickedSettingsAt > 0) {
                    // Previous candidate did not open Usage menu; dismiss popover and advance
                    try {
                        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true }));
                    } catch(e) {}
                }

                // Heuristic order adjustment: on Antigravity header bar, button index 0 is often Search, index 1 is Gear Settings
                const ordered = candidates.slice();
                if (ordered.length >= 2 && !(ordered[0].getAttribute('aria-label') || '').toLowerCase().includes('setting')) {
                    const preferred = ordered[1];
                    ordered.splice(1, 1);
                    ordered.unshift(preferred);
                }

                if (triedCandidateIndex < ordered.length && triedCandidateIndex < 4) {
                    const btn = ordered[triedCandidateIndex];
                    triedCandidateIndex++;
                    clickedSettingsAt = now;
                    postMsg({ action: 'usageProgress', message: 'Đang mở cài đặt tài khoản...' });
                    simulateTap(btn);
                }
            }

            window.__agRunUsageProbe = function(reset) {
                if (reset) {
                    clickedUsageAt = 0;
                    clickedSettingsAt = 0;
                    triedCandidateIndex = 0;
                    lastEmittedHash = '';
                }
                if (!emitIfSnapshotReady(true)) {
                    probeActive = true;
                    if (probeTimer) clearInterval(probeTimer);
                    probeTimer = setInterval(probeTick, 420);
                    probeTick();
                }
            };

            // Passive observer (captures Usage immediately whenever dialog updates or opens manually)
            let passiveDebounce = null;
            const obs = new MutationObserver(function() {
                if (passiveDebounce) return;
                passiveDebounce = setTimeout(function() {
                    passiveDebounce = null;
                    emitIfSnapshotReady(false);
                }, 280);
            });
            if (document.body) {
                obs.observe(document.body, { childList: true, characterData: true, subtree: true });
            }

            if (\(autoFlag)) {
                window.__agRunUsageProbe(true);
            }
        })();
        """
    }
}
