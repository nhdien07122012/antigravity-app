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
        view.backgroundColor = .systemBackground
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
    let autoCloseOnCapture: Bool
    let onCaptured: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = InteractiveUsageWebViewController(
            targetUrl: targetUrl,
            workspace: workspace,
            autoCloseOnCapture: autoCloseOnCapture,
            onCaptured: onCaptured
        )
        return UINavigationController(rootViewController: vc)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}

private final class InteractiveUsageWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let targetUrl: URL
    private let workspace: RemoteWorkspace?
    private let autoCloseOnCapture: Bool
    private let onCaptured: () -> Void
    private var webView: WKWebView!

    init(targetUrl: URL, workspace: RemoteWorkspace?, autoCloseOnCapture: Bool, onCaptured: @escaping () -> Void) {
        self.targetUrl = targetUrl
        self.workspace = workspace
        self.autoCloseOnCapture = autoCloseOnCapture
        self.onCaptured = onCaptured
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

        let readNowItem = UIBarButtonItem(
            title: "Đọc Ngay",
            style: .done,
            target: self,
            action: #selector(handleReadNow)
        )
        let reloadItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(handleReload)
        )
        navigationItem.rightBarButtonItems = [readNowItem, reloadItem]

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.allowsInlineMediaPlayback = true
        let proxy = WeakUsageScriptMessageHandler(delegate: self)
        config.userContentController.add(proxy, name: "antigravityUsage")

        let earlyScript = WKUserScript(
            source: UsageQuotaService.shared.buildEarlyStartJavaScript(spoofVisibility: false),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(earlyScript)

        let script = WKUserScript(
            source: UsageQuotaService.shared.buildProbeJavaScript(autoNavigate: true),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(script)

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.navigationDelegate = self
        webView.uiDelegate = self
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

    @objc private func handleReadNow() {
        webView.evaluateJavaScript("window.__agBroadcastUsageTrigger && window.__agBroadcastUsageTrigger(true);", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("window.__agBroadcastUsageTrigger && window.__agBroadcastUsageTrigger(false);", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "antigravityUsage",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        if action == "usageSnapshotDetected" {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                UsageQuotaService.shared.ingestRawPayload(body, workspace: self.workspace, source: "interactive")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if self.autoCloseOnCapture {
                    self.dismiss(animated: true) {
                        self.onCaptured()
                    }
                } else {
                    self.onCaptured()
                }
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
    @Published private(set) var lastDiagnostics: String?

    private var probeWebView: WKWebView?
    private var cachedSnapshots: [String: UsageQuotaSnapshot] = [:]
    private var activeFetchWorkspace: RemoteWorkspace?
    private var activeFetchLiveUrl: URL?
    private var hasAttemptedAccountMismatchRecovery = false
    private var didStartInitialProbeOnLoad = false
    private var collectedFrameDiags: [String] = []
    private var timeoutTask: Task<Void, Never>?
    private var refreshContinuations: [CheckedContinuation<Void, Never>] = []

    private let cacheStorageKey = "ag_usage_quota_snapshots_v1"
    private let learnedLabelsStorageKey = "ag_usage_learned_labels_v1"
    private let staleThresholdSeconds: TimeInterval = 45.0

    private var learnedMenuLabels: [String] {
        UserDefaults.standard.stringArray(forKey: learnedLabelsStorageKey) ?? []
    }

    private func recordLearnedLabels(_ rawLabels: [String]) {
        let ignored: Set<String> = ["settings", "close", "done", "cancel", "hủy", "đóng", "<", "back"]
        var existing = learnedMenuLabels
        var changed = false
        for raw in rawLabels {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = clean.lowercased()
            if clean.count >= 2 && clean.count <= 40 && !ignored.contains(lower) {
                if !existing.contains(where: { $0.lowercased() == lower }) {
                    existing.insert(clean, at: 0)
                    changed = true
                }
            }
        }
        if existing.count > 8 {
            existing = Array(existing.prefix(8))
        }
        if changed {
            UserDefaults.standard.set(existing, forKey: learnedLabelsStorageKey)
        }
    }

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

    func effectiveProbeUrl(for workspace: RemoteWorkspace?, liveUrl: URL? = nil) -> URL {
        let fallback = URL(string: "https://antigravity.google.com/")!

        let resolvedHostUrl: URL? = {
            if let live = liveUrl, let host = live.host?.lowercased(), host.contains("antigravity.google.") {
                return live
            }
            if let wsUrl = workspace?.url, let parsed = URL(string: wsUrl), let host = parsed.host?.lowercased(), host.contains("antigravity.google.") {
                return parsed
            }
            return nil
        }()

        let scheme = resolvedHostUrl?.scheme ?? "https"
        let host = resolvedHostUrl?.host ?? "antigravity.google.com"
        let baseRoot = "\(scheme)://\(host)/"

        let liveIdx = resolvedHostUrl.flatMap { WorkspaceStore.shared.extractSessionIndex(from: $0) }
        let wsIdx = workspace?.sessionIndex
        let chosenIdx = (wsIdx?.isEmpty == false) ? wsIdx : liveIdx
        let emailHint = (workspace?.isAccountExplicitlySelected == true) ? workspace?.accountEmail : nil

        let effective = WorkspaceStore.shared.applySessionIndex(chosenIdx, accountEmail: emailHint, to: baseRoot)
        return URL(string: effective) ?? fallback
    }

    // MARK: - Public Lifecycle Triggers
    func activeContextDidChange(workspace: RemoteWorkspace?, liveUrl: URL? = nil, forceRefreshIfVisibleTab: AppTab) {
        let key = accountKey(for: workspace)
        currentSnapshot = cachedSnapshots[key]
        if forceRefreshIfVisibleTab == .usage {
            onUsageTabSelected(workspace: workspace, liveUrl: liveUrl)
        } else if currentSnapshot != nil {
            syncState = .loaded
        }
    }

    func onUsageTabSelected(workspace: RemoteWorkspace?, liveUrl: URL? = nil) {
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

        refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: true)
    }

    func refreshUsageAsync(workspace: RemoteWorkspace?, liveUrl: URL? = nil) async {
        await withCheckedContinuation { continuation in
            refreshContinuations.append(continuation)
            if !syncState.isLoading {
                refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: true)
            }
        }
    }

    func refreshUsage(workspace: RemoteWorkspace?, liveUrl: URL? = nil, forceReload: Bool = true) {
        activeFetchWorkspace = workspace
        activeFetchLiveUrl = liveUrl
        hasAttemptedAccountMismatchRecovery = false
        didStartInitialProbeOnLoad = false
        collectedFrameDiags = []

        let key = accountKey(for: workspace)
        if let cached = cachedSnapshots[key] {
            currentSnapshot = cached
        }

        syncState = .loading("Đang kết nối phiên Antigravity nền...")
        lastDiagnostics = nil
        scheduleFetchTimeout()

        let wv = ensureProbeWebView()
        let url = effectiveProbeUrl(for: workspace, liveUrl: liveUrl)

        if forceReload || wv.url == nil {
            wv.load(URLRequest(url: url))
        } else {
            didStartInitialProbeOnLoad = true
            syncState = .loading("Đang mở bảng Usage tự động...")
            wv.evaluateJavaScript("window.__agBroadcastUsageTrigger && window.__agBroadcastUsageTrigger(true);", completionHandler: nil)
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
            try? await Task.sleep(nanoseconds: 24_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            guard self.syncState.isLoading else { return }

            if let wv = self.probeWebView {
                self.collectedFrameDiags = []
                wv.evaluateJavaScript("window.__agRequestAllFramesDiag && window.__agRequestAllFramesDiag();", completionHandler: nil)
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !Task.isCancelled, self.syncState.isLoading else { return }

                if !self.collectedFrameDiags.isEmpty {
                    self.lastDiagnostics = self.collectedFrameDiags.joined(separator: "\n---\n")
                } else {
                    self.lastDiagnostics = "URL=\(wv.url?.absoluteString ?? "nil") | no-diag-frame"
                }
            }
            self.syncState = .error("Chưa tự động mở được bảng Usage. Nhấn \"Mở Usage Gốc\" để hệ thống tự đồng bộ ngay khi bạn mở Usage.")
            self.completePendingContinuations()
        }
    }

    // MARK: - Ingest Parsed Payload (from Probe, Interactive Sheet, or Live Workspace Tab)
    func ingestRawPayload(_ body: [String: Any], workspace: RemoteWorkspace?, source: String) {
        let detectedEmail = (body["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedSessionIdx = (body["sessionIndex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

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
                didStartInitialProbeOnLoad = false
                syncState = .loading("Đang đồng bộ đúng tài khoản \(expectedEmail)...")
                let baseContinue = WorkspaceStore.shared.cleanContinueTargetUrl(from: effectiveProbeUrl(for: ws, liveUrl: activeFetchLiveUrl).absoluteString)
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
        if let trail = body["clickTrail"] as? [String], !trail.isEmpty {
            recordLearnedLabels(trail)
        }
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
        lastDiagnostics = nil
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

        let earlyScript = WKUserScript(
            source: buildEarlyStartJavaScript(spoofVisibility: true),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(earlyScript)

        let script = WKUserScript(
            source: buildProbeJavaScript(autoNavigate: true),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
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
        if let host = webView.url?.host?.lowercased(), host.contains("accounts.google.") {
            timeoutTask?.cancel()
            syncState = .loginRequired("Phiên Google đang yêu cầu xác nhận hoặc đăng nhập lại tài khoản.")
            completePendingContinuations()
            return
        }

        let shouldReset = !didStartInitialProbeOnLoad
        didStartInitialProbeOnLoad = true
        if shouldReset {
            syncState = .loading("Đang tìm và mở mục Usage...")
        }
        let resetArg = shouldReset ? "true" : "false"
        webView.evaluateJavaScript("window.__agBroadcastUsageTrigger && window.__agBroadcastUsageTrigger(\(resetArg));", completionHandler: nil)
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
        case "usageFrameDiag":
            if let diag = body["diagnostics"] as? String, !diag.isEmpty {
                if !collectedFrameDiags.contains(diag) {
                    collectedFrameDiags.append(diag)
                }
            }
        case "usageLoginRequired":
            timeoutTask?.cancel()
            syncState = .loginRequired("Phiên Google chưa đăng nhập hoặc cần xác nhận tài khoản.")
            completePendingContinuations()
        case "usageProbeFailed":
            timeoutTask?.cancel()
            if let diag = body["diagnostics"] as? String, !diag.isEmpty {
                if !collectedFrameDiags.contains(diag) {
                    collectedFrameDiags.append(diag)
                }
                lastDiagnostics = collectedFrameDiags.joined(separator: "\n---\n")
            }
            let msg = body["message"] as? String ?? "Chưa tìm thấy bảng Usage trên giao diện web."
            syncState = .error(msg)
            completePendingContinuations()
        default:
            break
        }
    }

    // MARK: - AtDocumentStart Visibility & Frame-Loop Keep-Alive Script
    func buildEarlyStartJavaScript(spoofVisibility: Bool) -> String {
        let spoofFlag = spoofVisibility ? "true" : "false"
        return """
        (function() {
            if (window.__agEarlyUsageHooked) return;
            window.__agEarlyUsageHooked = true;

            if (\(spoofFlag)) {
                try {
                    Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
                    Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
                    document.hasFocus = function() { return true; };
                } catch(e) {}

                try {
                    const origRAF = window.requestAnimationFrame ? window.requestAnimationFrame.bind(window) : null;
                    const origCAF = window.cancelAnimationFrame ? window.cancelAnimationFrame.bind(window) : null;
                    const rafHandles = {};
                    let nextHandle = 1;

                    window.requestAnimationFrame = function(cb) {
                        const h = nextHandle++;
                        const rec = { done: false, tid: 0, oid: 0 };
                        rafHandles[h] = rec;

                        rec.tid = setTimeout(function() {
                            if (!rec.done) {
                                rec.done = true;
                                delete rafHandles[h];
                                try { cb(performance.now()); } catch(e) {}
                            }
                        }, 32);

                        if (origRAF) {
                            try {
                                rec.oid = origRAF(function(ts) {
                                    if (!rec.done) {
                                        rec.done = true;
                                        clearTimeout(rec.tid);
                                        delete rafHandles[h];
                                        try { cb(ts); } catch(e) {}
                                    }
                                });
                            } catch(e) {}
                        }
                        return h;
                    };

                    window.cancelAnimationFrame = function(h) {
                        const rec = rafHandles[h];
                        if (!rec) return;
                        rec.done = true;
                        if (rec.tid) clearTimeout(rec.tid);
                        if (rec.oid && origCAF) {
                            try { origCAF(rec.oid); } catch(e) {}
                        }
                        delete rafHandles[h];
                    };
                } catch(e) {}
            }
        })();
        """
    }

    // MARK: - Shadow-DOM & Iframe-Piercing Usage Extractor + Smart Probe JS
    func buildProbeJavaScript(autoNavigate: Bool) -> String {
        let autoFlag = autoNavigate ? "true" : "false"
        let learnedJsonData = try? JSONSerialization.data(withJSONObject: learnedMenuLabels, options: [])
        let learnedJsonStr = learnedJsonData.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let escapedLearnedJson = learnedJsonStr
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        (function() {
            const host = (window.location.hostname || '').toLowerCase();
            const isTopFrame = (window === window.top);
            if (!isTopFrame && (host.indexOf('ogs.google.') !== -1 || host.indexOf('accounts.google.') !== -1 || host.indexOf('gstatic.') !== -1)) {
                return;
            }
            if (window.__agUsageProbeInstalled) return;
            window.__agUsageProbeInstalled = true;

            const LEARNED_LABELS = JSON.parse("\(escapedLearnedJson)");
            let userClickTrail = [];
            try {
                document.addEventListener('click', function(ev) {
                    if (!ev.isTrusted) return;
                    const t = ev.target && ev.target.closest ? ev.target.closest('button, [role="button"], [role="menuitem"], [role="listitem"], a, li, [tabindex]') : ev.target;
                    const raw = t ? (t.innerText || t.getAttribute('aria-label') || '').replace(/\\s+/g, ' ').trim() : '';
                    if (raw && raw.length >= 2 && raw.length <= 40) {
                        userClickTrail.push(raw);
                        if (userClickTrail.length > 6) userClickTrail.shift();
                    }
                }, true);
            } catch(e) {}

            function postMsg(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityUsage) {
                        window.webkit.messageHandlers.antigravityUsage.postMessage(payload);
                    }
                } catch(e) {}
            }

            // Traverse Light DOM + Open Shadow DOMs + Same-Origin Iframes recursively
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
                            if (child.shadowRoot) {
                                stack.push(child.shadowRoot);
                            }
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
                    if (cur.shadowRoot) {
                        stack.push(cur.shadowRoot);
                    }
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

            function isVisible(el) {
                if (!el) return false;
                let cur = el;
                while (cur) {
                    if (cur.nodeType === 1) {
                        const style = window.getComputedStyle(cur);
                        if (style.display === 'none' || style.visibility === 'hidden' || parseFloat(style.opacity || '1') <= 0.05) {
                            return false;
                        }
                    }
                    cur = parentOrShadowHost(cur);
                }
                if (!el.getBoundingClientRect) return false;
                const rect = el.getBoundingClientRect();
                return rect.width > 0 && rect.height > 0;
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
                        const els = collectElementsDeep(document, '[aria-label*="@"], [data-email]');
                        for (let i = 0; i < els.length; i++) {
                            const txt = els[i].getAttribute('data-email') || els[i].getAttribute('aria-label') || '';
                            const m = txt.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/);
                            if (m) { email = m[0]; break; }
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

            function simulateTap(el) {
                if (!el) return;
                try {
                    const r = el.getBoundingClientRect();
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

            function collectElementVisibleTextDeep(root) {
                const texts = collectTextNodesDeep(root);
                let combined = '';
                for (let i = 0; i < texts.length; i++) {
                    const p = texts[i].parentElement || parentOrShadowHost(texts[i]);
                    if (p && isVisible(p)) {
                        combined += texts[i].nodeValue.trim() + '\\n';
                    }
                }
                return combined;
            }

            function findUsageContainer() {
                const dialogs = collectElementsDeep(document, '[role="dialog"], [aria-modal="true"], dialog, md-dialog');
                for (let i = dialogs.length - 1; i >= 0; i--) {
                    const d = dialogs[i];
                    if (!isVisible(d)) continue;
                    const txt = d.innerText || collectElementVisibleTextDeep(d);
                    if (/\\d+\\s*%/.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude|limit)/i.test(txt)) {
                        return d;
                    }
                }

                const tNodes = collectTextNodesDeep(document.body || document.documentElement);
                let anchorEl = null;
                for (let i = 0; i < tNodes.length; i++) {
                    const v = (tNodes[i].nodeValue || '').trim();
                    if (/^(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude\\s+and\\s+gpt)/i.test(v)) {
                        const parent = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                        if (parent && isVisible(parent) && !closestDeep(parent, 'textarea, [contenteditable="true"], pre, code')) {
                            anchorEl = parent;
                            break;
                        }
                    }
                }
                if (!anchorEl) return null;

                let cur = anchorEl;
                let best = null;
                while (cur && cur !== document.body && cur !== document.documentElement) {
                    const txt = cur.innerText || collectElementVisibleTextDeep(cur);
                    if (/\\d+\\s*%/.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude)/i.test(txt)) {
                        best = cur;
                        if (txt.length <= 2200) {
                            const rect = cur.getBoundingClientRect ? cur.getBoundingClientRect() : null;
                            if (rect && rect.height >= 100) {
                                return cur;
                            }
                        }
                    }
                    cur = parentOrShadowHost(cur);
                }
                return best;
            }

            function parseVisualLines(container) {
                const pieces = [];
                const tNodes = collectTextNodesDeep(container);
                for (let i = 0; i < tNodes.length; i++) {
                    const node = tNodes[i];
                    const text = (node.nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!text) continue;
                    const parent = node.parentElement || parentOrShadowHost(node);
                    if (!parent || !isVisible(parent)) continue;
                    const cls = (parent.className && typeof parent.className === 'string') ? parent.className : '';
                    if (/material-icons|google-symbols|material-symbols/i.test(cls) && /^[a-z0-9_]+$/.test(text)) {
                        continue;
                    }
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
                    const rawText = container.innerText || collectElementVisibleTextDeep(container);
                    return rawText.split(/\\r?\\n/).map(function(s) {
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

                    if (/^resets?\\s+in\\b/i.test(joined)) {
                        if (lastMetric && !lastMetric.resetText) {
                            lastMetric.resetText = joined;
                        } else if (pendingLabelMetric && !pendingLabelMetric.resetText) {
                            pendingLabelMetric.resetText = joined;
                        }
                        continue;
                    }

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
                        ensureGroup('Antigravity Quota');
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

            function findUsageButtonElement() {
                const tNodes = collectTextNodesDeep(document.body || document.documentElement);
                for (let i = tNodes.length - 1; i >= 0; i--) {
                    const v = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!v || v.length > 42) continue;

                    const matchesLearned = LEARNED_LABELS.some(function(lbl) {
                        return lbl.toLowerCase() === v.toLowerCase();
                    });
                    const matchesUsageKeyword = (/\\b(usage|quota|ai\\s*usage|model\\s*usage|plan\\s*&\\s*usage|usage\\s*&\\s*limits|usage\\s*&\\s*quota|subscription\\s*&\\s*usage)\\b|hạn\\s*mức/i.test(v));

                    if (matchesLearned || matchesUsageKeyword) {
                        const parent = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                        if (!parent || !isVisible(parent)) continue;
                        if (closestDeep(parent, 'textarea, [contenteditable="true"], pre, code, h1, h2')) continue;

                        const r = parent.getBoundingClientRect();
                        if (r.width < 10 || r.height < 8) continue;

                        // Skip "< Usage" heading at top of sheet or "Give Feedback"
                        if (/feedback/i.test(v)) continue;
                        const headerCheck = parentOrShadowHost(parent);
                        if (headerCheck) {
                            const ht = (headerCheck.innerText || '').trim();
                            if (/^[<\\u2039\\u2190]?\\s*usage$/i.test(ht) && headerCheck.querySelector('svg, button')) {
                                const prevBtn = headerCheck.querySelector('button');
                                if (prevBtn && (prevBtn.innerText || '').indexOf('Usage') === -1) {
                                    continue;
                                }
                            }
                        }

                        const clickable = closestDeep(parent, 'button, [role="button"], [role="menuitem"], [role="listitem"], [role="option"], md-list-item, md-menu-item, li, a, [tabindex], [jsaction]') || parent;
                        if (clickable && isVisible(clickable)) {
                            return clickable;
                        }
                    }
                }

                const ariaCandidates = collectElementsDeep(document, '[aria-label*="Usage" i], [title*="Usage" i], [data-testid*="usage" i]');
                for (let i = ariaCandidates.length - 1; i >= 0; i--) {
                    const el = ariaCandidates[i];
                    if (isVisible(el)) return el;
                }
                return null;
            }

            function getOpenDialogs() {
                return collectElementsDeep(document, '[role="dialog"], [aria-modal="true"], dialog, md-dialog').filter(isVisible);
            }

            function isSettingsDialogOpen() {
                const dialogs = getOpenDialogs();
                for (let i = dialogs.length - 1; i >= 0; i--) {
                    const txt = (dialogs[i].innerText || collectElementVisibleTextDeep(dialogs[i])).toLowerCase();
                    if (txt.indexOf('general') !== -1 || txt.indexOf('appearance') !== -1 || txt.indexOf('notifications') !== -1 || txt.indexOf('models') !== -1 || txt.indexOf('settings') !== -1) {
                        return dialogs[i];
                    }
                }
                return null;
            }

            function scrollDialogContainers(dlg) {
                if (!dlg) return false;
                let scrolledAny = false;
                const scrollables = [dlg].concat(collectElementsDeep(dlg, '*'));
                for (let i = 0; i < scrollables.length; i++) {
                    const el = scrollables[i];
                    if (el.scrollHeight && el.clientHeight && el.scrollHeight > el.clientHeight + 20) {
                        const prev = el.scrollTop || 0;
                        el.scrollTop = Math.min(el.scrollHeight, prev + Math.max(260, el.clientHeight * 0.7));
                        if ((el.scrollTop || 0) !== prev) {
                            scrolledAny = true;
                        }
                    }
                }
                return scrolledAny;
            }

            function findSubmenuCandidatesInDialog(dlg, triedMap) {
                if (!dlg) return [];
                const tNodes = collectTextNodesDeep(dlg);
                const picks = [];
                const seenLabels = new Set();

                for (let i = 0; i < tNodes.length; i++) {
                    const text = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!text || text.length < 2 || text.length > 48) continue;
                    const lower = text.toLowerCase();
                    if (triedMap[lower] || seenLabels.has(lower)) continue;

                    const parent = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                    if (!parent || !isVisible(parent)) continue;
                    if (closestDeep(parent, 'textarea, input, h1, h2')) continue;

                    // Skip obvious non-quota sections
                    if (/^(settings|general|application|appearance|shortcuts|notifications|browser|give feedback|close|done|sign out|<)$/i.test(lower)) {
                        continue;
                    }

                    let priority = 0;
                    if (LEARNED_LABELS.some(function(l) { return l.toLowerCase() === lower; })) {
                        priority = 300;
                    } else if (/\\b(usage|quota)\\b/i.test(lower)) {
                        priority = 250;
                    } else if (/^models$/i.test(lower)) {
                        priority = 150;
                    } else if (/google\\s*ai|ai\\s*pro|ai\\s*ultra|plan|subscription|billing|account|@/i.test(lower)) {
                        priority = 120;
                    } else {
                        // Also check user profile / trailing row (like "Giàu Lê" at bottom of Settings)
                        const clickableParent = closestDeep(parent, 'button, [role="button"], [role="menuitem"], [role="listitem"], a, [tabindex], [jsaction]');
                        if (clickableParent) {
                            const cr = clickableParent.getBoundingClientRect();
                            if (cr.width >= 150 && cr.top >= 120) {
                                priority = 40;
                            }
                        }
                    }

                    if (priority > 0) {
                        const target = closestDeep(parent, 'button, [role="button"], [role="menuitem"], [role="listitem"], a, li, [tabindex], [jsaction]') || parent;
                        if (target && isVisible(target)) {
                            seenLabels.add(lower);
                            picks.push({ el: target, key: lower, label: text, priority: priority });
                        }
                    }
                }

                picks.sort(function(a, b) { return b.priority - a.priority; });
                return picks;
            }

            function findDialogBackButton(dlg) {
                if (!dlg) return null;
                const btns = collectElementsDeep(dlg, 'button, [role="button"], md-icon-button');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top <= 160 && r.left <= 95 && r.width <= 64) {
                        const aria = (b.getAttribute('aria-label') || b.innerText || '').toLowerCase();
                        if (/close|đóng|x/i.test(aria) && !/back|chevron|arrow/i.test(aria)) continue;
                        return b;
                    }
                }
                return null;
            }

            function isUsageViewHeadingVisible() {
                const dialogs = collectElementsDeep(document, '[role="dialog"], [aria-modal="true"], dialog, md-dialog');
                for (let i = dialogs.length - 1; i >= 0; i--) {
                    const d = dialogs[i];
                    if (!isVisible(d)) continue;
                    const t = (d.innerText || collectElementVisibleTextDeep(d)).trim();
                    const firstLine = (t.split(/\\r?\\n/)[0] || '').trim().toLowerCase();
                    if ((firstLine === 'usage' || /^<\\s*usage$/i.test(firstLine)) &&
                        !/(customizations|theme|language|dark mode|sign out)/i.test(t)) {
                        return true;
                    }
                }
                return false;
            }

            function inspectTopBarCandidates() {
                const scored = [];
                const seen = new Set();
                const vw = window.innerWidth || 390;
                const all = collectElementsDeep(document, 'button, [role="button"], md-icon-button, md-filled-tonal-icon-button, [tabindex="0"], [jsaction], [aria-label], [title]');

                function addHeaderCandidate(el) {
                    if (!el || !isVisible(el) || seen.has(el)) return;
                    seen.add(el);

                    if (el.tagName && el.tagName.toLowerCase() === 'a') {
                        const href = (el.getAttribute('href') || '').trim();
                        if (href && href !== '#' && !href.startsWith('javascript:')) return;
                    }
                    if (closestDeep(el, '.boqOnegoogleliteOgbOneGoogleBar, #gb')) return;
                    if (el.querySelector && el.querySelector('img')) return;

                    const rect = el.getBoundingClientRect();
                    if (rect.top < 0 || rect.top > 150) return;
                    if (rect.width < 18 || rect.width > 72 || rect.height < 18 || rect.height > 72) return;

                    const aria = (el.getAttribute('aria-label') || '').trim();
                    const title = (el.getAttribute('title') || el.getAttribute('data-tooltip') || '').trim();
                    const testId = (el.getAttribute('data-testid') || '').trim();
                    const inner = (el.innerText || '').trim().toLowerCase();
                    const svgTitleEl = el.querySelector ? el.querySelector('svg title') : null;
                    const svgTitle = svgTitleEl ? (svgTitleEl.textContent || '') : '';
                    const combined = (aria + ' ' + title + ' ' + testId + ' ' + svgTitle + ' ' + inner).toLowerCase();

                    if (/^(setting|settings|tune|cài đặt|preferences|usage|hạn mức)/i.test(combined) ||
                        /setting|cài đặt|preferences|usage/i.test(combined)) {
                        scored.push({ el: el, score: 500, left: rect.left, label: combined || 'settings-labeled' });
                        return;
                    }

                    if (rect.left < 88) return;
                    if (rect.right > vw - 42) return;

                    if (/search|tìm|refresh|reload|tải lại|feedback|phản hồi|report|back|close|đóng|sign\\s*out|google\\s*account|new|add|pin|more/i.test(combined)) {
                        return;
                    }

                    const svg = el.querySelector ? el.querySelector('svg') : (el.shadowRoot ? el.shadowRoot.querySelector('svg') : null);
                    if (svg) {
                        const pathEls = svg.querySelectorAll('path');
                        const circleEls = svg.querySelectorAll('circle');
                        const totalD = Array.from(pathEls).map(function(p) { return p.getAttribute('d') || ''; }).join('');
                        const looksLikeSearch = (circleEls.length === 1 && pathEls.length === 1 && totalD.length < 40);
                        const looksLikeGear = !looksLikeSearch && (totalD.length >= 90 || (circleEls.length >= 1 && totalD.length >= 60));
                        scored.push({
                            el: el,
                            score: looksLikeGear ? 120 : (looksLikeSearch ? 5 : 40),
                            left: rect.left,
                            label: (aria || title || testId || inner || 'svg-' + pathEls.length + 'p-' + circleEls.length + 'c-len' + totalD.length)
                        });
                    }
                }

                for (let i = 0; i < all.length; i++) {
                    addHeaderCandidate(all[i]);
                }

                if (scored.length === 0) {
                    const svgs = collectElementsDeep(document, 'svg');
                    for (let i = 0; i < svgs.length; i++) {
                        const s = svgs[i];
                        const sr = s.getBoundingClientRect ? s.getBoundingClientRect() : null;
                        if (!sr || sr.top < 0 || sr.top > 150 || sr.left < 88 || sr.width > 44) continue;
                        const host = parentOrShadowHost(s);
                        if (host) addHeaderCandidate(host);
                    }
                }

                scored.sort(function(a, b) {
                    if (b.score !== a.score) return b.score - a.score;
                    return a.left - b.left;
                });

                return scored;
            }

            function collectFrameDiag() {
                try {
                    const topBtns = inspectTopBarCandidates().slice(0, 6).map(function(c) {
                        return c.label + '@x' + Math.round(c.left);
                    });
                    const acct = readAccount();
                    const iframes = Array.from(document.querySelectorAll('iframe')).map(function(fr) {
                        const r = fr.getBoundingClientRect();
                        return (fr.src || fr.id || 'no-src').slice(0, 60) + '(' + Math.round(r.width) + 'x' + Math.round(r.height) + ')';
                    });
                    const dialogs = collectElementsDeep(document, '[role="dialog"], [aria-modal="true"], dialog').filter(isVisible);
                    const dlgText = dialogs.map(function(d) {
                        return (d.innerText || collectElementVisibleTextDeep(d)).replace(/\\s+/g, ' ').trim().slice(0, 480);
                    }).join(' | ');
                    const bodyTxt = (document.body ? document.body.innerText : '').replace(/\\s+/g, ' ').trim().slice(0, 120);
                    const vis = document.visibilityState + '/' + (document.hidden ? 'H' : 'V');
                    const wh = (window.innerWidth || 0) + 'x' + (window.innerHeight || 0);
                    return '[' + (isTopFrame ? 'TOP' : 'IFRAME') + ' ' + vis + ' ' + wh + '] ' +
                        location.href.slice(0, 75) + ' | email=' + (acct.email || '-') +
                        ' | iframes=' + JSON.stringify(iframes) +
                        ' | btns=[' + topBtns.join(',') + '] | dlgs=[' + dlgText + '] | body=' + bodyTxt;
                } catch(e) {
                    return 'diag-err';
                }
            }

            window.__agGetUsageDiagnostics = collectFrameDiag;

            function broadcastToChildFrames(msg) {
                try {
                    for (let i = 0; i < window.frames.length; i++) {
                        try { window.frames[i].postMessage(msg, '*'); } catch(e) {}
                    }
                } catch(e) {}
            }

            window.__agBroadcastUsageTrigger = function(reset) {
                if (window.__agRunUsageProbe) {
                    window.__agRunUsageProbe(!!reset);
                }
                broadcastToChildFrames({ type: '__AG_TRIGGER_USAGE_PROBE__', reset: !!reset });
            };

            window.__agRequestAllFramesDiag = function() {
                postMsg({ action: 'usageFrameDiag', diagnostics: collectFrameDiag() });
                broadcastToChildFrames({ type: '__AG_COLLECT_USAGE_DIAG__' });
            };

            window.addEventListener('message', function(ev) {
                const d = ev && ev.data;
                if (!d || typeof d !== 'object') return;
                if (d.type === '__AG_TRIGGER_USAGE_PROBE__') {
                    window.__agBroadcastUsageTrigger(!!d.reset);
                } else if (d.type === '__AG_COLLECT_USAGE_DIAG__') {
                    window.__agRequestAllFramesDiag();
                }
            });

            let probeActive = false;
            let probeTimer = null;
            let clickedUsageAt = 0;
            let clickedSettingsAt = 0;
            let triedCandidateIndex = 0;
            let dialogScrollCount = 0;
            let triedSubmenuMap = {};
            let subMenuOpenedAt = 0;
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
                    clickTrail: userClickTrail,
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

                if (isTopFrame && host.indexOf('accounts.google.') !== -1) {
                    postMsg({ action: 'usageLoginRequired' });
                    stopProbe();
                    return;
                }

                if (emitIfSnapshotReady(false)) {
                    return;
                }

                const now = Date.now();

                if (clickedUsageAt > 0 && (now - clickedUsageAt) < 4200) {
                    return;
                }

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

                if (subMenuOpenedAt > 0 && (now - subMenuOpenedAt) < 1100) {
                    return;
                }

                const openSettingsDlg = isSettingsDialogOpen();
                if (openSettingsDlg) {
                    // 1. Scroll down inside Settings sheet to reveal any rows below fold (e.g. Usage below Giàu Lê)
                    if (dialogScrollCount < 2) {
                        dialogScrollCount++;
                        if (scrollDialogContainers(openSettingsDlg)) {
                            postMsg({ action: 'usageProgress', message: 'Đang cuộn tìm mục Usage...' });
                            return;
                        }
                    }

                    // 2. Explore submenus inside Settings (Models, Account/Profile/Plan, Learned)
                    const subPicks = findSubmenuCandidatesInDialog(openSettingsDlg, triedSubmenuMap);
                    if (subPicks.length > 0 && Object.keys(triedSubmenuMap).length < 4) {
                        const pick = subPicks[0];
                        triedSubmenuMap[pick.key] = true;
                        subMenuOpenedAt = now;
                        postMsg({ action: 'usageProgress', message: 'Đang kiểm tra mục ' + pick.label + '...' });
                        simulateTap(pick.el);
                        return;
                    }
                } else if (subMenuOpenedAt > 0 && Object.keys(triedSubmenuMap).length < 4) {
                    // We entered a sub-page of Settings (e.g. Models) that had neither Usage nor % left -> go back
                    const anyDlg = getOpenDialogs().slice(-1)[0];
                    const backBtn = findDialogBackButton(anyDlg);
                    if (backBtn) {
                        subMenuOpenedAt = now;
                        simulateTap(backBtn);
                        return;
                    }
                }

                if (clickedSettingsAt > 0 && (now - clickedSettingsAt) < 1100) {
                    return;
                }

                // Only click next top-bar icon if we have not exhausted Settings exploration
                const candidates = inspectTopBarCandidates();
                if (candidates.length === 0) {
                    return;
                }

                if (triedCandidateIndex < candidates.length && triedCandidateIndex < 6 && !openSettingsDlg) {
                    if (clickedSettingsAt > 0) {
                        try {
                            document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true, composed: true }));
                        } catch(e) {}
                    }
                    const picked = candidates[triedCandidateIndex];
                    triedCandidateIndex++;
                    clickedSettingsAt = now;
                    dialogScrollCount = 0;
                    triedSubmenuMap = {};
                    subMenuOpenedAt = 0;
                    postMsg({ action: 'usageProgress', message: 'Đang mở cài đặt tài khoản...' });
                    simulateTap(picked.el);
                } else if (!openSettingsDlg || Object.keys(triedSubmenuMap).length >= 1) {
                    const diagStr = collectFrameDiag();
                    if (isTopFrame && document.querySelectorAll('iframe').length > 0) {
                        stopProbe();
                        return;
                    }
                    postMsg({
                        action: 'usageProbeFailed',
                        message: 'Chưa tự động mở được bảng Usage. Nhấn "Mở Usage Gốc" để đồng bộ trực tiếp.',
                        diagnostics: diagStr
                    });
                    stopProbe();
                }
            }

            window.__agRunUsageProbe = function(reset) {
                if (reset) {
                    clickedUsageAt = 0;
                    clickedSettingsAt = 0;
                    triedCandidateIndex = 0;
                    dialogScrollCount = 0;
                    triedSubmenuMap = {};
                    subMenuOpenedAt = 0;
                    lastEmittedHash = '';
                }
                if (!emitIfSnapshotReady(true)) {
                    probeActive = true;
                    if (probeTimer) clearInterval(probeTimer);
                    probeTimer = setInterval(probeTick, 380);
                    probeTick();
                }
            };

            let passiveDebounce = null;
            const obs = new MutationObserver(function() {
                if (passiveDebounce) return;
                passiveDebounce = setTimeout(function() {
                    passiveDebounce = null;
                    emitIfSnapshotReady(false);
                }, 260);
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
