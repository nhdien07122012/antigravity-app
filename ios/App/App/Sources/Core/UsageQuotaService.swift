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

enum UsageTabTriggerSource {
    case tabSwitch
    case viewAppear
    case contextChange
    case manual
}

// MARK: - Vietnamese Localization Helper for Antigravity English Quota UI
enum UsageVietnameseLocalizer {
    static func localize(_ snapshot: UsageQuotaSnapshot) -> UsageQuotaSnapshot {
        var copy = snapshot
        copy.planName = localizePlanName(snapshot.planName)
        copy.planSubtitle = localizePlanSubtitle(snapshot.planSubtitle)
        copy.upgradeLabel = localizeUpgradeLabel(snapshot.upgradeLabel)
        copy.groups = snapshot.groups.map { group in
            UsageModelGroup(
                name: localizeGroupName(group.name),
                metrics: group.metrics.map { localizeMetric($0) }
            )
        }
        return copy
    }

    static func localizeMetric(_ metric: UsageLimitMetric) -> UsageLimitMetric {
        let rawLabel = metric.label.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedLabel = rawLabel
        var parsedReset = localizeResetText(metric.resetText)

        // Match new Antigravity copy:
        // "You have used some of your weekly limit, it will fully refresh in 6 days, 15 hours."
        // "You have used some of your 5-hour limit, it will fully refresh in 3 hours, 22 minutes."
        let sentencePattern = "^you\\s+have\\s+used\\s+(?:some|most|all|part|a\\s+portion|\\d+%)\\s+of\\s+your\\s+(.+?)\\s+limit(?:[,.;]?\\s*(?:and\\s+)?(?:it\\s+will\\s+)?(?:fully\\s+)?(?:refresh(?:es)?|reset(?:s)?)\\s+in\\s+(.+?))?\\.?$"
        if let regex = try? NSRegularExpression(pattern: sentencePattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: rawLabel, range: NSRange(rawLabel.startIndex..., in: rawLabel)),
           let windowRange = Range(match.range(at: 1), in: rawLabel) {
            let windowPart = String(rawLabel[windowRange])
            parsedLabel = localizeLimitWindow(windowPart)
            if match.range(at: 2).location != NSNotFound,
               let resetRange = Range(match.range(at: 2), in: rawLabel) {
                let dur = localizeDuration(String(rawLabel[resetRange]))
                if !dur.isEmpty {
                    parsedReset = "Đặt lại sau \(dur)"
                }
            }
        } else {
            let noUsagePattern = "^you\\s+(?:have\\s+not|haven't)\\s+used\\s+(?:any\\s+of\\s+)?your\\s+(.+?)\\s+limit\\.?$"
            if let regex = try? NSRegularExpression(pattern: noUsagePattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: rawLabel, range: NSRange(rawLabel.startIndex..., in: rawLabel)),
               let windowRange = Range(match.range(at: 1), in: rawLabel) {
                parsedLabel = localizeLimitWindow(String(rawLabel[windowRange]))
            } else {
                parsedLabel = localizeMetricLabel(rawLabel)
            }
        }

        return UsageLimitMetric(
            label: parsedLabel,
            percentLeft: metric.percentLeft,
            resetText: parsedReset
        )
    }

    private static func normalizeEnglishWords(_ input: String) -> String {
        var s = input
        let wordNumbers: [(String, String)] = [
            ("\\btwenty[- ]four\\b", "24"),
            ("\\btwelve\\b", "12"),
            ("\\beight\\b", "8"),
            ("\\bseven\\b", "7"),
            ("\\bsix\\b", "6"),
            ("\\bfive\\b", "5"),
            ("\\bfour\\b", "4"),
            ("\\bthree\\b", "3"),
            ("\\btwo\\b", "2"),
            ("\\bone\\b", "1")
        ]
        for (pat, rep) in wordNumbers {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                s = regex.stringByReplacingMatches(in: s, options: [], range: NSRange(s.startIndex..., in: s), withTemplate: rep)
            }
        }
        return s
    }

    static func localizeGroupName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Hạn Mức Mô Hình" }
        let lower = trimmed.lowercased()

        if lower == "gemini models" { return "Các Mô Hình Gemini" }
        if lower == "claude and gpt models" || lower == "claude & gpt models" {
            return "Các Mô Hình Claude & GPT"
        }
        if lower == "claude models" { return "Các Mô Hình Claude" }
        if lower == "gpt models" { return "Các Mô Hình GPT" }
        if lower == "openai models" { return "Các Mô Hình OpenAI" }
        if lower == "antigravity quota" || lower == "quota" { return "Hạn Mức Antigravity" }
        if lower == "other models" { return "Các Mô Hình Khác" }
        if lower == "models" { return "Các Mô Hình" }

        if let regex = try? NSRegularExpression(pattern: "^(.+?)\\s+models?$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            let subject = String(trimmed[range])
                .replacingOccurrences(of: " and ", with: " & ", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return "Các Mô Hình \(subject)"
        }
        return trimmed
    }

    static func localizeMetricLabel(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Giới hạn sử dụng" }

        // Normalize previously cached awkward strings like "Giới hạn Gemini 4 Carbon Medium Weekly"
        if trimmed.hasPrefix("Giới hạn ") {
            let tail = String(trimmed.dropFirst("Giới hạn ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let r1 = try? NSRegularExpression(pattern: "^(.+?)\\s+(weekly|daily|monthly|hourly|\\d+h|\\d+d|\\d+m)$", options: [.caseInsensitive]),
               let m1 = r1.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)),
               let modelRange = Range(m1.range(at: 1), in: tail),
               let unitRange = Range(m1.range(at: 2), in: tail) {
                let modelPart = String(tail[modelRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let unitPart = localizeLimitWindow(String(tail[unitRange]))
                return "\(modelPart) (\(unitPart))"
            }
        }

        // Normalize English number words ("Five Hour Limit Remaining" -> "5 Hour Limit")
        trimmed = normalizeEnglishWords(trimmed)
        if let remRegex = try? NSRegularExpression(pattern: "\\s+(?:remaining|left)$", options: [.caseInsensitive]) {
            trimmed = remRegex.stringByReplacingMatches(in: trimmed, options: [], range: NSRange(trimmed.startIndex..., in: trimmed), withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lower = trimmed.lowercased()
        if lower == "weekly limit" { return "Giới hạn tuần" }
        if lower == "daily limit" { return "Giới hạn ngày" }
        if lower == "monthly limit" { return "Giới hạn tháng" }
        if lower == "hourly limit" { return "Giới hạn giờ" }
        if lower == "session limit" { return "Giới hạn phiên" }
        if lower == "rate limit" { return "Giới hạn tần suất" }
        if lower == "token limit" { return "Giới hạn token" }
        if lower == "quota limit" || lower == "usage limit" { return "Giới hạn hạn mức" }

        if let regex = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*h(?:our(?:s)?)?\\s+limit$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(match.range(at: 1), in: trimmed) {
            return "Giới hạn \(trimmed[r]) giờ"
        }

        if let regex = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*d(?:ay(?:s)?)?\\s+limit$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(match.range(at: 1), in: trimmed) {
            return "Giới hạn \(trimmed[r]) ngày"
        }

        if let regex = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*m(?:in(?:ute)?(?:s)?)?\\s+limit$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(match.range(at: 1), in: trimmed) {
            return "Giới hạn \(trimmed[r]) phút"
        }

        // Model + limit pattern: e.g. "Gemini 4 Carbon Medium Weekly limit" or "Gemini 4 Hydrogen Extra High 5h limit"
        if let regex = try? NSRegularExpression(pattern: "^(.+?)\\s+(weekly|daily|monthly|hourly|session|\\d+\\s*[- ]?\\s*h(?:our(?:s)?)?|\\d+\\s*[- ]?\\s*d(?:ay(?:s)?)?|\\d+\\s*[- ]?\\s*m(?:in(?:ute)?(?:s)?)?)\\s+limit$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let modelRange = Range(match.range(at: 1), in: trimmed),
           let windowRange = Range(match.range(at: 2), in: trimmed) {
            let modelName = String(trimmed[modelRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let windowLabel = localizeLimitWindow(String(trimmed[windowRange]))
            if !modelName.isEmpty {
                return "\(modelName) (\(windowLabel))"
            }
            return windowLabel
        }

        if let regex = try? NSRegularExpression(pattern: "^(.+?)\\s+limit$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(match.range(at: 1), in: trimmed) {
            trimmed = String(trimmed[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            return "Giới hạn \(trimmed)"
        }

        return trimmed
    }

    private static func localizeLimitWindow(_ windowRaw: String) -> String {
        let normalized = normalizeEnglishWords(windowRaw.trimmingCharacters(in: .whitespacesAndNewlines))
        let lower = normalized.lowercased()
        if lower == "weekly" || lower == "week" { return "Giới hạn tuần" }
        if lower == "daily" || lower == "day" { return "Giới hạn ngày" }
        if lower == "monthly" || lower == "month" { return "Giới hạn tháng" }
        if lower == "hourly" || lower == "hour" { return "Giới hạn giờ" }
        if lower == "session" { return "Giới hạn phiên" }
        if let r = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*h(?:our(?:s)?)?$", options: [.caseInsensitive]),
           let m = r.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let g = Range(m.range(at: 1), in: lower) {
            return "Giới hạn \(lower[g]) giờ"
        }
        if let r = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*d(?:ay(?:s)?)?$", options: [.caseInsensitive]),
           let m = r.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let g = Range(m.range(at: 1), in: lower) {
            return "Giới hạn \(lower[g]) ngày"
        }
        if let r = try? NSRegularExpression(pattern: "^(\\d+)\\s*[- ]?\\s*m(?:in(?:ute)?(?:s)?)?$", options: [.caseInsensitive]),
           let m = r.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let g = Range(m.range(at: 1), in: lower) {
            return "Giới hạn \(lower[g]) phút"
        }
        return "Giới hạn \(normalized)"
    }

    static func localizeResetText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // Already Vietnamese
        if lower.hasPrefix("đặt lại") || lower.hasPrefix("sắp đặt lại") {
            return trimmed
        }

        if lower == "resets soon" || lower == "resetting soon" || lower == "resetting" {
            return "Sắp đặt lại"
        }
        if lower == "resets today" { return "Đặt lại hôm nay" }
        if lower == "resets tomorrow" { return "Đặt lại vào ngày mai" }

        if let regex = try? NSRegularExpression(pattern: "^(?:(?:it\\s+will\\s+)?(?:fully\\s+)?refresh(?:es)?|resets?)\\s+in\\s+(.+?)\\.?$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            let durationRaw = String(trimmed[range])
            return "Đặt lại sau \(localizeDuration(durationRaw))"
        }

        if let regex = try? NSRegularExpression(pattern: "^resets?\\s+at\\s+(.+?)\\.?$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            return "Đặt lại lúc \(trimmed[range])"
        }

        return trimmed
    }

    private static func localizeDuration(_ input: String) -> String {
        var text = normalizeEnglishWords(input)
            .replacingOccurrences(of: ",", with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        if text.lowercased().contains("less than") && text.lowercased().contains("minute") {
            return "chưa tới 1 phút"
        }
        if text.hasPrefix("<") && text.lowercased().hasSuffix("m") {
            let digits = text.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
            if let val = Int(digits) {
                return "chưa tới \(val) phút"
            }
        }

        let rules: [(String, String)] = [
            ("\\b(\\d+)\\s*days?\\b", "$1 ngày"),
            ("\\b(\\d+)\\s*hours?\\b", "$1 giờ"),
            ("\\b(\\d+)\\s*hrs?\\b", "$1 giờ"),
            ("\\b(\\d+)\\s*minutes?\\b", "$1 phút"),
            ("\\b(\\d+)\\s*mins?\\b", "$1 phút"),
            ("\\b(\\d+)\\s*seconds?\\b", "$1 giây"),
            ("\\b(\\d+)\\s*secs?\\b", "$1 giây"),
            ("\\b(\\d+)\\s*d\\b", "$1 ngày"),
            ("\\b(\\d+)\\s*h\\b", "$1 giờ"),
            ("\\b(\\d+)\\s*m\\b", "$1 phút"),
            ("\\b(\\d+)\\s*s\\b", "$1 giây")
        ]

        for (pattern, replacement) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let nsRange = NSRange(text.startIndex..., in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: nsRange, withTemplate: replacement)
            }
        }

        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func localizePlanName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower == "free plan" || lower == "free" { return "Gói Miễn Phí" }
        if lower == "pro plan" { return "Gói Pro" }
        if lower == "current plan" { return "Gói hiện tại" }
        return trimmed
    }

    static func localizePlanSubtitle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if let regex = try? NSRegularExpression(pattern: "^higher\\s+limits?\\s+on\\s+(.+)$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            return "Hạn mức cao hơn trên \(trimmed[range])"
        }
        if lower == "higher limits" || lower == "includes higher limits" {
            return "Bao gồm hạn mức cao hơn"
        }
        if lower == "upgrade for higher limits" {
            return "Nâng cấp để tăng hạn mức"
        }
        if lower == "no active subscription" {
            return "Chưa đăng ký gói trả phí"
        }
        return trimmed
    }

    static func localizeUpgradeLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if let regex = try? NSRegularExpression(pattern: "^upgrade\\s+to\\s+(.+)$", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            return "Nâng cấp lên \(trimmed[range])"
        }
        if lower == "upgrade plan" { return "Nâng cấp gói" }
        if lower == "upgrade" { return "Nâng cấp" }
        if lower == "manage plan" { return "Quản lý gói" }
        if lower == "manage" { return "Quản lý" }
        return trimmed
    }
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
        title = "Bảng Hạn Mức Trực Tiếp (Web)"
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
            source: UsageQuotaService.shared.buildProbeJavaScript(autoNavigate: true, isInteractive: true),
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

        if action == "usageAccountContext" {
            let topEmail = (body["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let topIdx = (body["sessionIndex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor in
                UsageQuotaService.shared.updateTopFrameAccountContext(email: topEmail, sessionIndex: topIdx)
            }
            return
        }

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
    private var warmAccountKey: String = ""
    private var isProbePageReady: Bool = false
    private var cachedSnapshots: [String: UsageQuotaSnapshot] = [:]
    private var activeFetchWorkspace: RemoteWorkspace?
    private var activeFetchLiveUrl: URL?
    private var hasAttemptedAccountMismatchRecovery = false
    private var latestProbeTopEmail: String?
    private var latestProbeTopSessionIndex: String?
    private var lastSyncStartedAt: Date?
    private var lastBackgroundWarmSyncAt: Date?
    private var lastWorkspaceActivityAt: Date?
    private var lastInteractiveCaptureAt: Date?
    private var lastSyncAccountKey: String = ""
    private var collectedFrameDiags: [String] = []
    private var timeoutTask: Task<Void, Never>?
    private var warmFallbackTask: Task<Void, Never>?
    private var deferredWorkspaceSyncTask: Task<Void, Never>?
    private var refreshContinuations: [CheckedContinuation<Void, Never>] = []

    private let cacheStorageKey = "ag_usage_quota_snapshots_v1"
    private let learnedLabelsStorageKey = "ag_usage_learned_labels_v1"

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
        var localized: [String: UsageQuotaSnapshot] = [:]
        for (k, v) in dict {
            localized[k] = UsageVietnameseLocalizer.localize(v)
        }
        self.cachedSnapshots = localized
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
    func updateTopFrameAccountContext(email: String?, sessionIndex: String?) {
        if let e = email?.trimmingCharacters(in: .whitespacesAndNewlines), !e.isEmpty {
            latestProbeTopEmail = e
        }
        if let idx = sessionIndex?.trimmingCharacters(in: .whitespacesAndNewlines), !idx.isEmpty {
            latestProbeTopSessionIndex = idx
        }
    }

    func activeContextDidChange(workspace: RemoteWorkspace?, liveUrl: URL? = nil, forceRefreshIfVisibleTab: AppTab) {
        let key = accountKey(for: workspace)
        let localizedSnap = cachedSnapshots[key].map { UsageVietnameseLocalizer.localize($0) }
        let isFreshSnap: Bool = {
            guard let snap = localizedSnap else { return false }
            let age = Date().timeIntervalSince(snap.fetchedAt)
            let noNewerChat = (lastWorkspaceActivityAt ?? .distantPast) <= snap.fetchedAt
            return age < 90.0 && noNewerChat
        }()
        if !warmAccountKey.isEmpty && warmAccountKey != key && !isFreshSnap {
            teardownProbeWebView()
        } else if isFreshSnap && isProbePageReady {
            warmAccountKey = key
        }
        currentSnapshot = localizedSnap
        if forceRefreshIfVisibleTab == .usage {
            onUsageTabSelected(workspace: workspace, liveUrl: liveUrl, trigger: .contextChange)
        } else {
            if currentSnapshot != nil {
                syncState = .loaded
            }
            if !isFreshSnap {
                syncAlongsideWorkspaceIfNeeded(workspace: workspace, liveUrl: liveUrl, delaySeconds: 1.5)
            }
        }
    }

    /// Runs a low-priority warm background sync right alongside the active Workspace tab so Usage is pre-synced before switching tabs.
    func syncAlongsideWorkspaceIfNeeded(workspace: RemoteWorkspace?, liveUrl: URL? = nil, delaySeconds: TimeInterval = 1.6) {
        let key = accountKey(for: workspace)
        deferredWorkspaceSyncTask?.cancel()
        deferredWorkspaceSyncTask = Task { @MainActor [weak self] in
            if delaySeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            }
            guard !Task.isCancelled, let self = self else { return }
            self.deferredWorkspaceSyncTask = nil
            if self.syncState.isLoading && key == self.lastSyncAccountKey {
                return
            }
            let now = Date()
            if let snap = self.cachedSnapshots[key],
               now.timeIntervalSince(snap.fetchedAt) < 60.0,
               (self.lastWorkspaceActivityAt ?? .distantPast) <= snap.fetchedAt {
                return
            }
            if let lastBg = self.lastBackgroundWarmSyncAt,
               key == self.lastSyncAccountKey,
               now.timeIntervalSince(lastBg) < 20.0,
               (self.lastWorkspaceActivityAt ?? .distantPast) <= (self.cachedSnapshots[key]?.fetchedAt ?? .distantPast) {
                return
            }
            self.lastBackgroundWarmSyncAt = now
            self.refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: false)
        }
    }

    /// Called automatically whenever a conversation finishes in Workspace so updated quota is fetched quietly in parallel.
    func notifyWorkspaceActivityCompleted(workspace: RemoteWorkspace?, liveUrl: URL? = nil) {
        lastWorkspaceActivityAt = Date()
        syncAlongsideWorkspaceIfNeeded(workspace: workspace, liveUrl: liveUrl, delaySeconds: 1.2)
    }

    func onUsageTabSelected(workspace: RemoteWorkspace?, liveUrl: URL? = nil, trigger: UsageTabTriggerSource = .tabSwitch) {
        let key = accountKey(for: workspace)
        let cached = cachedSnapshots[key].map { UsageVietnameseLocalizer.localize($0) }
        currentSnapshot = cached

        let now = Date()
        if syncState.isLoading && key == lastSyncAccountKey {
            return
        }

        // Prevent duplicate SwiftUI (.onChange + .onAppear) firing simultaneously for the same tab tap
        if let lastStart = lastSyncStartedAt,
           key == lastSyncAccountKey,
           now.timeIntervalSince(lastStart) < 1.8,
           trigger != .manual {
            return
        }

        // Do not overwrite an immediate manual interactive sheet capture when sheet dismisses
        if trigger == .viewAppear,
           let lastInteractive = lastInteractiveCaptureAt,
           now.timeIntervalSince(lastInteractive) < 5.0 {
            if currentSnapshot != nil {
                syncState = .loaded
            }
            return
        }

        if let snap = cached {
            syncState = .loaded
            // If parallel Workspace sync already refreshed within the last 90s with no newer chat completion, display immediately at 0ms!
            let age = now.timeIntervalSince(snap.fetchedAt)
            let noNewerChat = (lastWorkspaceActivityAt ?? .distantPast) <= snap.fetchedAt
            if trigger != .manual && age < 90.0 && noNewerChat {
                return
            }
        }

        // Fast warm refresh (~1-2s when probeWebView is already warm alongside Workspace tab; auto-falls back to full reload if needed)
        refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: false)
    }

    func refreshUsageAsync(workspace: RemoteWorkspace?, liveUrl: URL? = nil) async {
        await withCheckedContinuation { continuation in
            refreshContinuations.append(continuation)
            if !syncState.isLoading {
                refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: false)
            }
        }
    }

    func refreshUsage(workspace: RemoteWorkspace?, liveUrl: URL? = nil, forceReload: Bool = false) {
        deferredWorkspaceSyncTask?.cancel()
        deferredWorkspaceSyncTask = nil
        let key = accountKey(for: workspace)
        activeFetchWorkspace = workspace
        activeFetchLiveUrl = liveUrl
        hasAttemptedAccountMismatchRecovery = false
        latestProbeTopEmail = nil
        latestProbeTopSessionIndex = nil
        collectedFrameDiags = []
        lastSyncStartedAt = Date()
        lastSyncAccountKey = key

        if let cached = cachedSnapshots[key] {
            currentSnapshot = UsageVietnameseLocalizer.localize(cached)
        }

        let canReuseWarm = !forceReload
            && isProbePageReady
            && warmAccountKey == key
            && (probeWebView?.url?.host?.lowercased().contains("antigravity.google.") == true)

        syncState = .loading("Đang đồng bộ hạn mức...")
        lastDiagnostics = nil

        if canReuseWarm, let wv = probeWebView {
            warmFallbackTask?.cancel()
            scheduleFetchTimeout(seconds: 26)
            scheduleWarmFallback(workspace: workspace, liveUrl: liveUrl, expectedKey: key)

            let labelsData = try? JSONSerialization.data(withJSONObject: learnedMenuLabels, options: [])
            let labelsJson = labelsData.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            let js = """
            if (window.__agBroadcastUpdateLearnedLabels) { window.__agBroadcastUpdateLearnedLabels(\(labelsJson)); }
            if (window.__agBroadcastUsageTrigger) { window.__agBroadcastUsageTrigger(true); }
            """
            wv.evaluateJavaScript(js) { [weak self] _, error in
                Task { @MainActor [weak self] in
                    guard let self = self, self.syncState.isLoading, self.lastSyncAccountKey == key else { return }
                    if error != nil {
                        self.warmFallbackTask?.cancel()
                        self.refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: true)
                    }
                }
            }
            return
        }

        warmFallbackTask?.cancel()
        warmAccountKey = key
        isProbePageReady = false
        scheduleFetchTimeout(seconds: 32)

        let wv = recreateProbeWebView()
        let url = effectiveProbeUrl(for: workspace, liveUrl: liveUrl)
        wv.load(URLRequest(url: url))
    }

    private func scheduleWarmFallback(workspace: RemoteWorkspace?, liveUrl: URL?, expectedKey: String) {
        warmFallbackTask?.cancel()
        warmFallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 7_500_000_000)
            guard !Task.isCancelled, let self = self else { return }
            guard self.syncState.isLoading, self.lastSyncAccountKey == expectedKey else { return }
            // Warm SPA didn't respond within 7.5s -> silently upgrade to clean full reload
            self.isProbePageReady = false
            self.refreshUsage(workspace: workspace, liveUrl: liveUrl, forceReload: true)
        }
    }

    private func completePendingContinuations() {
        let items = refreshContinuations
        refreshContinuations.removeAll()
        for c in items {
            c.resume()
        }
    }

    private func scheduleFetchTimeout(seconds: UInt64 = 32) {
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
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
            self.teardownProbeWebView()
            self.syncState = .error("Chưa tự động mở được bảng Usage ngầm. Nhấn \"Mở Web Gốc\" để đồng bộ trực tiếp một lần.")
            self.completePendingContinuations()
        }
    }

    // MARK: - Ingest Parsed Payload (from Probe, Interactive Sheet, or Live Workspace Tab)
    func ingestRawPayload(_ body: [String: Any], workspace: RemoteWorkspace?, source: String) {
        let rawPayloadEmail = (body["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPayloadSessionIdx = (body["sessionIndex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedEmail = (rawPayloadEmail?.isEmpty == false) ? rawPayloadEmail : (source == "probe" ? latestProbeTopEmail : nil)
        let detectedSessionIdx = (rawPayloadSessionIdx?.isEmpty == false) ? rawPayloadSessionIdx : (source == "probe" ? latestProbeTopSessionIndex : nil)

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

        let rawSnapshot = UsageQuotaSnapshot(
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
        let localizedSnapshot = UsageVietnameseLocalizer.localize(rawSnapshot)

        cachedSnapshots[resolvedKey] = localizedSnapshot
        if let targetWs {
            let wsFallbackKey = accountKey(for: targetWs)
            cachedSnapshots[wsFallbackKey] = localizedSnapshot
        }
        saveCache()

        if source == "interactive" {
            lastInteractiveCaptureAt = Date()
        }

        timeoutTask?.cancel()
        warmFallbackTask?.cancel()
        deferredWorkspaceSyncTask?.cancel()
        deferredWorkspaceSyncTask = nil
        if source == "probe" {
            // Keep warm probeWebView alive in memory with modal closed back to Home so next sync takes ~1-2s!
            isProbePageReady = true
            warmAccountKey = resolvedKey
            lastSyncAccountKey = resolvedKey
            lastBackgroundWarmSyncAt = Date()
            probeWebView?.evaluateJavaScript("window.__agCloseUsageModalAfterCapture && window.__agCloseUsageModalAfterCapture();", completionHandler: nil)
        } else if source == "interactive" {
            // Refresh warm state cleanly on next cycle
            isProbePageReady = false
        }
        currentSnapshot = localizedSnapshot
        syncState = .loaded
        lastDiagnostics = nil
        completePendingContinuations()
    }

    // MARK: - Hidden Live-Web Sync Setup & Teardown
    private func teardownProbeWebView() {
        warmFallbackTask?.cancel()
        isProbePageReady = false
        warmAccountKey = ""
        guard let existing = probeWebView else { return }
        existing.stopLoading()
        existing.navigationDelegate = nil
        existing.uiDelegate = nil
        existing.configuration.userContentController.removeScriptMessageHandler(forName: "antigravityUsage")
        existing.removeFromSuperview()
        probeWebView = nil
    }

    private func recreateProbeWebView() -> WKWebView {
        teardownProbeWebView()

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
            source: buildProbeJavaScript(autoNavigate: true, isInteractive: false),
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
            teardownProbeWebView()
            syncState = .loginRequired("Phiên Google đang yêu cầu xác nhận hoặc đăng nhập lại tài khoản.")
            completePendingContinuations()
            return
        }

        // Pass reset=false just like InteractiveUsageWebViewController so an already-active iframe probe is never interrupted
        if let host = webView.url?.host?.lowercased(), host.contains("antigravity.google.") {
            isProbePageReady = true
        }
        if syncState.isLoading {
            syncState = .loading("Đang mở bảng Usage ẩn trên web...")
        }
        webView.evaluateJavaScript("window.__agBroadcastUsageTrigger && window.__agBroadcastUsageTrigger(false);", completionHandler: nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === probeWebView {
            timeoutTask?.cancel()
            teardownProbeWebView()
            if syncState.isLoading {
                syncState = (currentSnapshot != nil) ? .loaded : .idle
                completePendingContinuations()
            }
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        timeoutTask?.cancel()
        teardownProbeWebView()
        syncState = .error("Không thể tải dữ liệu hạn mức: \(error.localizedDescription)")
        completePendingContinuations()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        timeoutTask?.cancel()
        teardownProbeWebView()
        syncState = .error("Tải trang hạn mức gián đoạn: \(error.localizedDescription)")
        completePendingContinuations()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "antigravityUsage",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "usageAccountContext":
            let topEmail = body["email"] as? String
            let topIdx = body["sessionIndex"] as? String
            updateTopFrameAccountContext(email: topEmail, sessionIndex: topIdx)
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
            warmFallbackTask?.cancel()
            teardownProbeWebView()
            syncState = .loginRequired("Phiên Google chưa đăng nhập hoặc cần xác nhận tài khoản.")
            completePendingContinuations()
        case "usageProbeFailed":
            timeoutTask?.cancel()
            warmFallbackTask?.cancel()
            teardownProbeWebView()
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
    func buildProbeJavaScript(autoNavigate: Bool, isInteractive: Bool = false) -> String {
        let autoFlag = autoNavigate ? "true" : "false"
        let interactiveFlag = isInteractive ? "true" : "false"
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

            const IS_INTERACTIVE = \(interactiveFlag);
            let LEARNED_LABELS = JSON.parse("\(escapedLearnedJson)");
            let userClickTrail = [];
            let explorerTrail = [];
            let navTrace = [];
            let manualPauseUntil = 0;

            function pushTrace(tag) {
                navTrace.push(tag);
                if (navTrace.length > 14) navTrace.shift();
            }

            function recordHumanInteraction(ev) {
                if (!ev || !ev.isTrusted) return;
                manualPauseUntil = Date.now() + 6000;
                try {
                    const path = ev.composedPath ? ev.composedPath() : [ev.target];
                    let pickedLabel = '';
                    for (let i = 0; i < path.length && i < 8; i++) {
                        const node = path[i];
                        if (!node || node.nodeType !== 1) continue;
                        const aria = (node.getAttribute && (node.getAttribute('aria-label') || node.getAttribute('title') || '')) || '';
                        const txt = (node.innerText || '').replace(/\\s+/g, ' ').trim();
                        const candidate = (txt && txt.length <= 42) ? txt : aria.replace(/\\s+/g, ' ').trim();
                        if (candidate && candidate.length >= 2 && candidate.length <= 42) {
                            pickedLabel = candidate;
                            if (node.matches && node.matches('button, [role="button"], [role="menuitem"], [role="listitem"], a, li, [tabindex]')) {
                                break;
                            }
                        }
                    }
                    if (pickedLabel && userClickTrail[userClickTrail.length - 1] !== pickedLabel) {
                        userClickTrail.push(pickedLabel);
                        if (userClickTrail.length > 8) userClickTrail.shift();
                    }
                } catch(e) {}
            }

            try {
                document.addEventListener('pointerdown', recordHumanInteraction, true);
                document.addEventListener('click', recordHumanInteraction, true);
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

            function isElementRendered(el, requireVerticalViewport) {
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
                const rect = el.getBoundingClientRect();
                if (rect.width <= 0 || rect.height <= 0) return false;
                const vw = window.innerWidth || document.documentElement.clientWidth || 390;
                const vh = window.innerHeight || document.documentElement.clientHeight || 844;
                if (rect.right <= 2 || rect.left >= vw - 2) {
                    return false;
                }
                if (requireVerticalViewport && (rect.bottom <= 2 || rect.top >= vh - 2)) {
                    return false;
                }
                return true;
            }

            function isVisible(el) {
                return isElementRendered(el, false);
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

            function findInteractiveRow(el, boundaryEl) {
                let cur = el;
                let fallbackCursorRow = null;
                while (cur && cur !== boundaryEl && cur !== document.body && cur !== document.documentElement) {
                    if (cur.matches && cur.matches('button, [role="button"], [role="menuitem"], [role="listitem"], [role="tab"], [role="option"], md-list-item, md-menu-item, a, li, [tabindex], [jsaction]')) {
                        return cur;
                    }
                    try {
                        const style = window.getComputedStyle(cur);
                        const r = cur.getBoundingClientRect ? cur.getBoundingClientRect() : null;
                        if (style && style.cursor === 'pointer' && r && r.width >= 72 && r.height >= 24 && r.height <= 220) {
                            fallbackCursorRow = cur;
                        } else if (!fallbackCursorRow && cur.tagName === 'DIV' && r && r.width >= 120 && r.height >= 28 && r.height <= 180) {
                            const txtLen = ((cur.innerText || '').trim()).length;
                            if (txtLen > 0 && txtLen <= 120) {
                                fallbackCursorRow = cur;
                            }
                        }
                    } catch(e) {}
                    cur = parentOrShadowHost(cur);
                }
                return fallbackCursorRow || el;
            }

            function simulateTap(el) {
                if (!el) return;
                try {
                    if (typeof el.scrollIntoView === 'function') {
                        el.scrollIntoView({ block: 'nearest', inline: 'nearest' });
                    }
                } catch(e) {}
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
                    if (/\\d+\\s*%/.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude|limit|giới\\s+hạn|mô\\s+hình)/i.test(txt)) {
                        return d;
                    }
                }

                const tNodes = collectTextNodesDeep(document.body || document.documentElement);
                let anchorEl = null;
                for (let i = 0; i < tNodes.length; i++) {
                    const v = (tNodes[i].nodeValue || '').trim();
                    if (/^(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude\\s+and\\s+gpt|giới\\s+hạn\\s+(tuần|5\\s*giờ)|các\\s+mô\\s+hình)/i.test(v)) {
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
                    if (/\\d+\\s*%/.test(txt) && /(weekly\\s+limit|5h\\s+limit|gemini\\s+models|claude|giới\\s+hạn|mô\\s+hình)/i.test(txt)) {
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
                    if (lower === 'usage' || lower === 'hạn mức' || lower === '<' || lower === 'close' || lower === 'done' || lower === 'đóng') {
                        continue;
                    }

                    if (/\\bupgrade\\s+to\\b|nâng\\s+cấp\\s+lên/i.test(joined)) {
                        const filtered = [];
                        for (let c = 0; c < chunks.length; c++) {
                            if (/upgrade\\s+to|nâng\\s+cấp\\s+lên/i.test(chunks[c])) {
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

                    if (/^google\\s+(ai|one)\\b/i.test(joined) || /^(ai\\s+pro|ai\\s+ultra|ai\\s+plus|free\\s+plan|gói\\s+miễn\\s+phí)$/i.test(joined)) {
                        planName = joined;
                        continue;
                    }

                    if (/^(higher\\s+limits|hạn\\s+mức\\s+cao\\s+hơn)\\b/i.test(joined)) {
                        planSubtitle = joined;
                        continue;
                    }

                    if (/^(?:resets?\\s+in|resets?\\s+at|resets?\\s+soon|(?:it\\s+will\\s+)?(?:fully\\s+)?refresh(?:es)?\\s+in|đặt\\s+lại\\s+sau|đặt\\s+lại\\s+lúc|sắp\\s+đặt\\s+lại)\\b/i.test(joined)) {
                        if (lastMetric && !lastMetric.resetText) {
                            lastMetric.resetText = joined;
                        } else if (pendingLabelMetric && !pendingLabelMetric.resetText) {
                            pendingLabelMetric.resetText = joined;
                        }
                        continue;
                    }

                    const pctMatch = joined.match(/(?:còn(?:\\s+lại)?\\s*)?(\\d{1,3})\\s*%\\s*(?:left|remaining|còn(?:\\s+lại)?)?/i);
                    const hasLimitWord = /\\b(?:weekly|daily|monthly|hourly|\\d+h|\\d+d)\\s+limit\\b|\\blimit\\b|giới\\s+hạn/i.test(joined);

                    if (pctMatch && hasLimitWord) {
                        const pctVal = parseInt(pctMatch[1], 10);
                        let label = '';
                        for (let c = 0; c < chunks.length; c++) {
                            const cleaned = chunks[c]
                                .replace(/(?:còn(?:\\s+lại)?\\s*)?\\d{1,3}\\s*%\\s*(?:left|remaining|còn(?:\\s+lại)?)?/gi, '')
                                .replace(/[·•|]+/g, ' ')
                                .replace(/\\s+/g, ' ')
                                .trim();
                            if (cleaned.length > 0) {
                                label += (label ? ' ' : '') + cleaned;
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

                    if (!pctMatch && joined.length >= 3 && joined.length <= 48 && !/^(?:resets?|it\\s+will\\s+(?:fully\\s+)?refresh|đặt\\s+lại)/i.test(joined)) {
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

            function findUsageButtonElement(rootScope) {
                const scopeEl = rootScope || document.body || document.documentElement;
                const tNodes = collectTextNodesDeep(scopeEl);
                for (let i = tNodes.length - 1; i >= 0; i--) {
                    const v = (tNodes[i].nodeValue || '').replace(/\\s+/g, ' ').trim();
                    if (!v || v.length > 48) continue;

                    const matchesLearned = LEARNED_LABELS.some(function(lbl) {
                        return lbl.toLowerCase() === v.toLowerCase();
                    });
                    const matchesUsageKeyword = (/\\b(usage|view\\s*usage|check\\s*usage|quota|ai\\s*usage|model\\s*usage|plan\\s*(?:&|and)?\\s*usage|usage\\s*(?:&|and)?\\s*limits?|usage\\s*(?:&|and)?\\s*quota|subscription\\s*(?:&|and)?\\s*usage|ai\\s*credits?)\\b|hạn\\s*mức|xem\\s*hạn\\s*mức/i.test(v));

                    if (matchesLearned || matchesUsageKeyword) {
                        const parent = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                        if (!parent || !isVisible(parent)) continue;
                        if (closestDeep(parent, 'textarea, [contenteditable="true"], pre, code')) continue;

                        const r = parent.getBoundingClientRect();
                        if (r.width < 10 || r.height < 8) continue;

                        if (/feedback|higher\\s+limits|upgrade/i.test(v)) continue;
                        const headerCheck = parentOrShadowHost(parent);
                        if (headerCheck) {
                            const ht = (headerCheck.innerText || '').trim();
                            if (/^[<\\u2039\\u2190]?\\s*(usage|hạn mức)$/i.test(ht) && headerCheck.querySelector('svg, button')) {
                                const prevBtn = headerCheck.querySelector('button');
                                if (prevBtn && (prevBtn.innerText || '').toLowerCase().indexOf('usage') === -1) {
                                    continue;
                                }
                            }
                        }

                        const clickable = findInteractiveRow(parent, scopeEl);
                        if (clickable && isVisible(clickable)) {
                            if ((clickable.tagName === 'H1' || clickable.tagName === 'H2') && !closestDeep(parent, 'button, [role="button"], a')) {
                                continue;
                            }
                            return { el: clickable, label: v };
                        }
                    }
                }

                const ariaCandidates = collectElementsDeep(scopeEl, '[aria-label*="Usage" i], [title*="Usage" i], [data-testid*="usage" i], [aria-label*="Quota" i], [data-testid*="quota" i]');
                for (let i = ariaCandidates.length - 1; i >= 0; i--) {
                    const el = ariaCandidates[i];
                    if (isVisible(el)) return { el: el, label: el.getAttribute('aria-label') || 'Usage' };
                }
                return null;
            }

            function getOpenDialogs() {
                const strict = collectElementsDeep(document, '[role="dialog"], [role="alertdialog"], [aria-modal="true"], dialog, md-dialog, [data-radix-dialog-content]').filter(isVisible);
                if (strict.length > 0) return strict;

                // Fallback for CSS-only drawer/sheet without [role="dialog"]
                const panels = collectElementsDeep(document, 'div, section, aside');
                const vw = window.innerWidth || 390;
                const vh = window.innerHeight || 844;
                for (let i = panels.length - 1; i >= 0; i--) {
                    const p = panels[i];
                    if (!isVisible(p) || p === document.body || p === document.documentElement) continue;
                    const style = window.getComputedStyle(p);
                    if (style.position !== 'fixed' && style.position !== 'absolute') continue;
                    const r = p.getBoundingClientRect();
                    if (r.width >= vw * 0.75 && r.height >= vh * 0.45) {
                        const visTxt = collectElementVisibleTextDeep(p);
                        if (/(settings|general|models|usage|notifications|got it|download this site|account|appearance|shortcuts|cài đặt|hạn mức)/i.test(visTxt)) {
                            return [p];
                        }
                    }
                }
                return [];
            }

            function findInterstitialDismissButton(dlg) {
                if (!dlg) return null;
                const visibleTxt = collectElementVisibleTextDeep(dlg).replace(/\\s+/g, ' ').trim();
                if (!visibleTxt || visibleTxt.length > 500) return null;
                const isKnownBanner = /(download\\s+this\\s+site|enable\\s+notifications|get\\s+notified\\s+when\\s+the\\s+agent|welcome\\s+to|what'?s\\s+new|install\\s+app)/i.test(visibleTxt);
                const candidates = collectElementsDeep(dlg, 'button, [role="button"], a');
                for (let i = 0; i < candidates.length; i++) {
                    const b = candidates[i];
                    if (!isVisible(b)) continue;
                    const lbl = (b.innerText || b.getAttribute('aria-label') || '').replace(/\\s+/g, ' ').trim();
                    if (!lbl || lbl.length > 28) continue;
                    if (/^(got\\s*it|ok|okay|dismiss|skip|not\\s*now|maybe\\s*later|no\\s*thanks|continue|i\\s*understand|đã\\s*hiểu|đóng|bỏ\\s*qua)$/i.test(lbl)) {
                        if (isKnownBanner || visibleTxt.length <= 260) {
                            return { el: b, label: lbl, sig: visibleTxt.slice(0, 80) };
                        }
                    }
                }
                return null;
            }

            const ROOT_SETTINGS_KEYWORDS = [
                'general', 'application', 'appearance', 'shortcuts',
                'notifications', 'models', 'browser', 'give feedback',
                'chung', 'ứng dụng', 'giao diện', 'phím tắt', 'thông báo', 'mô hình'
            ];

            function isRootSettingsMenu(dlg) {
                if (!dlg) return false;
                // Only inspect visible on-screen text (ignores translateX(-100%) / aria-hidden slide panels!)
                const visibleTxt = collectElementVisibleTextDeep(dlg).toLowerCase();
                let hits = 0;
                for (let i = 0; i < ROOT_SETTINGS_KEYWORDS.length; i++) {
                    if (visibleTxt.indexOf(ROOT_SETTINGS_KEYWORDS[i]) !== -1) hits++;
                }
                return hits >= 4;
            }

            function hasVisibleSpinner(dlg) {
                const scope = dlg || document.body;
                if (!scope) return false;
                const spin = collectElementsDeep(scope, '[role="progressbar"], [aria-busy="true"], .animate-spin, md-circular-progress');
                for (let i = 0; i < spin.length; i++) {
                    if (isVisible(spin[i])) return true;
                }
                return false;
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
                    if (!text || text.length < 2 || text.length > 52) continue;
                    const lower = text.toLowerCase();
                    if (triedMap[lower] || seenLabels.has(lower)) continue;

                    const parent = tNodes[i].parentElement || parentOrShadowHost(tNodes[i]);
                    if (!parent || !isVisible(parent)) continue;
                    if (closestDeep(parent, 'textarea, input')) continue;

                    if (/^(settings|cài đặt|give feedback|phản hồi|close|done|đóng|sign out|đăng xuất|<|x|cancel|hủy)$/i.test(lower)) {
                        continue;
                    }

                    const target = findInteractiveRow(parent, dlg);
                    if (!target || !isVisible(target) || target === dlg) continue;
                    const cr = target.getBoundingClientRect();
                    if (cr.width < 72 || cr.height < 20 || cr.height > 220) continue;

                    let priority = 0;
                    if (LEARNED_LABELS.some(function(l) { return l.toLowerCase() === lower; })) {
                        priority = 400;
                    } else if (/\\b(usage|quota|credits?)\\b|hạn\\s*mức/i.test(lower)) {
                        priority = 300;
                    } else if (/google\\s*ai|ai\\s*pro|ai\\s*ultra|ai\\s*plus|plan|subscription|billing|account|@/i.test(lower)) {
                        priority = 240;
                    } else if (/^models$|^mô hình$/i.test(lower)) {
                        priority = 220;
                    } else if (/^(application|general|ứng dụng|chung)$/i.test(lower)) {
                        priority = 140;
                    } else if (!/^(appearance|shortcuts|notifications|browser|giao diện|phím tắt|thông báo)$/i.test(lower)) {
                        // Profile / User name row at bottom of Settings (e.g. "Giàu Lê")
                        if (cr.width >= 110) {
                            priority = 250;
                        }
                    } else {
                        priority = 50;
                    }

                    if (priority > 0) {
                        seenLabels.add(lower);
                        picks.push({ el: target, inner: parent, key: lower, label: text, priority: priority });
                    }
                }

                picks.sort(function(a, b) { return b.priority - a.priority; });
                return picks;
            }

            function findDialogBackButton(dlg) {
                if (!dlg) return null;
                const btns = collectElementsDeep(dlg, 'button, [role="button"], md-icon-button, svg');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const r = b.getBoundingClientRect();
                    if (r.top >= 0 && r.top <= 180 && r.left <= 95 && r.width >= 10 && r.width <= 72 && r.height >= 10 && r.height <= 72) {
                        const aria = (b.getAttribute('aria-label') || b.getAttribute('title') || b.innerText || '').toLowerCase();
                        if (/close|đóng|dismiss/i.test(aria) && !/back|chevron|arrow/i.test(aria)) continue;
                        if (b.tagName && b.tagName.toLowerCase() === 'svg') {
                            return findInteractiveRow(b, dlg) || parentOrShadowHost(b) || b;
                        }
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
                    if ((firstLine === 'usage' || firstLine === 'hạn mức' || /^<\\s*(usage|hạn mức)$/i.test(firstLine)) &&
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
                    const dialogs = getOpenDialogs();
                    const dlgText = dialogs.map(function(d) {
                        return collectElementVisibleTextDeep(d).replace(/\\s+/g, ' ').trim().slice(0, 480);
                    }).join(' | ');
                    const bodyTxt = (document.body ? document.body.innerText : '').replace(/\\s+/g, ' ').trim().slice(0, 120);
                    const vis = document.visibilityState + '/' + (document.hidden ? 'H' : 'V');
                    const wh = (window.innerWidth || 0) + 'x' + (window.innerHeight || 0);
                    return '[' + (isTopFrame ? 'TOP' : 'IFRAME') + ' ' + vis + ' ' + wh + '] ' +
                        location.href.slice(0, 75) + ' | email=' + (acct.email || '-') +
                        ' | iframes=' + JSON.stringify(iframes) +
                        ' | btns=[' + topBtns.join(',') + '] | dlgs=[' + dlgText + '] | trace=[' + navTrace.join('>') + '] | body=' + bodyTxt;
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

            window.__agBroadcastUpdateLearnedLabels = function(labels) {
                if (Array.isArray(labels)) {
                    LEARNED_LABELS = labels;
                }
                broadcastToChildFrames({ type: '__AG_UPDATE_LEARNED_LABELS__', labels: LEARNED_LABELS });
            };

            function findCloseModalButton(dlg) {
                if (!dlg) return null;
                const btns = collectElementsDeep(dlg, 'button, [role="button"], md-icon-button');
                for (let i = 0; i < btns.length; i++) {
                    const b = btns[i];
                    if (!isVisible(b)) continue;
                    const aria = (b.getAttribute('aria-label') || b.getAttribute('title') || b.innerText || '').trim().toLowerCase();
                    if (/^(close|đóng|done|x|×)$/i.test(aria) || aria.indexOf('close') !== -1) {
                        return b;
                    }
                }
                return null;
            }

            let closeModalTimer = null;
            function closeUsageModalStep(remainingSteps) {
                if (IS_INTERACTIVE || remainingSteps <= 0) return;
                const openDialogs = getOpenDialogs();
                if (openDialogs.length === 0) return;
                const topDlg = openDialogs[openDialogs.length - 1];
                const closeBtn = findCloseModalButton(topDlg);
                if (closeBtn) {
                    simulateTap(closeBtn);
                } else {
                    const backBtn = findDialogBackButton(topDlg);
                    if (backBtn) {
                        simulateTap(backBtn);
                    } else {
                        try {
                            document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true, composed: true }));
                        } catch(e) {}
                    }
                }
                closeModalTimer = setTimeout(function() { closeUsageModalStep(remainingSteps - 1); }, 180);
            }

            window.__agCloseUsageModalAfterCapture = function() {
                closeUsageModalStep(5);
                broadcastToChildFrames({ type: '__AG_CLOSE_USAGE_MODAL__' });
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
                } else if (d.type === '__AG_UPDATE_LEARNED_LABELS__') {
                    window.__agBroadcastUpdateLearnedLabels(d.labels);
                } else if (d.type === '__AG_CLOSE_USAGE_MODAL__') {
                    window.__agCloseUsageModalAfterCapture();
                }
            });

            let probeActive = false;
            let navTimer = null;
            let snapshotWatchTimer = null;
            let capturedCompleted = false;
            let hadCapturedSnapshotOnce = false;
            let clickedUsageAt = 0;
            let clickedSettingsAt = 0;
            let triedCandidateIndex = 0;
            let dialogScrollCount = 0;
            let subScrollDone = false;
            let triedSubmenuMap = {};
            let subMenuOpenedAt = 0;
            let backClickedAt = 0;
            let dismissedInterstitialAt = 0;
            let dismissedSignatures = {};
            let escSubCount = 0;
            let rootReopenCount = 0;
            let lastEmittedHash = '';
            let observedShadowRoots = new WeakSet();

            if (isTopFrame) {
                const topAcct = readAccount();
                if (topAcct.email || topAcct.sessionIndex) {
                    postMsg({ action: 'usageAccountContext', email: topAcct.email, sessionIndex: topAcct.sessionIndex });
                }
            }

            function emitIfSnapshotReady(force) {
                if (capturedCompleted && !force) return true;
                const snap = extractUsageSnapshot();
                if (!snap) return false;
                const acct = readAccount();
                const hash = JSON.stringify(snap) + '|' + acct.email + '|' + acct.sessionIndex;
                if (!force && hash === lastEmittedHash) return true;
                lastEmittedHash = hash;
                capturedCompleted = true;
                hadCapturedSnapshotOnce = true;
                const combinedTrail = userClickTrail.length > 0 ? userClickTrail : explorerTrail;
                postMsg({
                    action: 'usageSnapshotDetected',
                    email: acct.email,
                    sessionIndex: acct.sessionIndex,
                    clickTrail: combinedTrail,
                    snapshot: snap
                });
                stopProbe(true);
                return true;
            }

            function stopProbe(alsoStopWatcher) {
                probeActive = false;
                if (navTimer) {
                    clearInterval(navTimer);
                    navTimer = null;
                }
                if (alsoStopWatcher && snapshotWatchTimer) {
                    clearInterval(snapshotWatchTimer);
                    snapshotWatchTimer = null;
                }
            }

            function attachShadowObservers() {
                try {
                    const all = collectElementsDeep(document, '*');
                    for (let i = 0; i < all.length; i++) {
                        const sr = all[i].shadowRoot;
                        if (sr && !observedShadowRoots.has(sr)) {
                            observedShadowRoots.add(sr);
                            const sObs = new MutationObserver(schedulePassiveCheck);
                            sObs.observe(sr, { childList: true, characterData: true, subtree: true });
                        }
                    }
                } catch(e) {}
            }

            function probeTick() {
                if (!probeActive) return;

                if (isTopFrame) {
                    const topAcct = readAccount();
                    if (topAcct.email || topAcct.sessionIndex) {
                        postMsg({ action: 'usageAccountContext', email: topAcct.email, sessionIndex: topAcct.sessionIndex });
                    }
                    if (host.indexOf('accounts.google.') !== -1) {
                        postMsg({ action: 'usageLoginRequired' });
                        stopProbe(true);
                        return;
                    }
                    // Outer antigravity.google host wraps the actual app inside a cross-origin iframe
                    if (document.querySelectorAll('iframe').length > 0 || (host.indexOf('antigravity.google.') !== -1 && host.indexOf('usercontent') === -1)) {
                        return;
                    }
                }

                if (emitIfSnapshotReady(false)) {
                    return;
                }

                const now = Date.now();

                // In interactive mode, temporarily yield auto-clicking for 6s after a human tap without killing watcher
                if (IS_INTERACTIVE && now < manualPauseUntil) {
                    return;
                }

                if (clickedUsageAt > 0 && (now - clickedUsageAt) < 1800) {
                    return;
                }
                if (backClickedAt > 0 && (now - backClickedAt) < 450) {
                    const quickDialogs = getOpenDialogs();
                    const quickTop = quickDialogs.length > 0 ? quickDialogs[quickDialogs.length - 1] : null;
                    if (!quickTop || !isRootSettingsMenu(quickTop)) {
                        return;
                    }
                    backClickedAt = 0;
                }
                if (dismissedInterstitialAt > 0 && (now - dismissedInterstitialAt) < 450) {
                    if (getOpenDialogs().length > 0) {
                        return;
                    }
                    dismissedInterstitialAt = 0;
                }

                const usagePick = findUsageButtonElement(null);
                if (usagePick && usagePick.el && !triedSubmenuMap['__usage_' + usagePick.label.toLowerCase()]) {
                    triedSubmenuMap['__usage_' + usagePick.label.toLowerCase()] = true;
                    if (usagePick.label) explorerTrail.push(usagePick.label);
                    pushTrace('usage:' + usagePick.label);
                    clickedUsageAt = now;
                    postMsg({ action: 'usageProgress', message: 'Đang mở chi tiết Usage...' });
                    simulateTap(usagePick.el);
                    return;
                }

                if (isUsageViewHeadingVisible()) {
                    postMsg({ action: 'usageProgress', message: 'Đang đọc dữ liệu từ bảng Usage...' });
                    return;
                }

                const openDialogs = getOpenDialogs();
                const topDlg = openDialogs.length > 0 ? openDialogs[openDialogs.length - 1] : null;

                if (topDlg && !isRootSettingsMenu(topDlg) && !isUsageViewHeadingVisible()) {
                    const dismissPick = findInterstitialDismissButton(topDlg);
                    if (dismissPick && !dismissedSignatures[dismissPick.sig]) {
                        dismissedSignatures[dismissPick.sig] = true;
                        dismissedInterstitialAt = now;
                        escSubCount = 0;
                        pushTrace('dismiss:' + dismissPick.label);
                        postMsg({ action: 'usageProgress', message: 'Đang đóng thông báo màn hình web...' });
                        simulateTap(dismissPick.el);
                        return;
                    }
                }

                if (topDlg && isRootSettingsMenu(topDlg)) {
                    escSubCount = 0;
                    subScrollDone = false;
                    // 1. Check high-priority targets immediately (LEARNED_LABELS, Usage, Models, profile) before wasting scroll time
                    const subPicks = findSubmenuCandidatesInDialog(topDlg, triedSubmenuMap);
                    if (subPicks.length > 0 && (subPicks[0].priority >= 220 || dialogScrollCount >= 2) && Object.keys(triedSubmenuMap).length < 9) {
                        const pick = subPicks[0];
                        triedSubmenuMap[pick.key] = true;
                        if (pick.label) explorerTrail.push(pick.label);
                        pushTrace('sub:' + pick.label);
                        subMenuOpenedAt = now;
                        subScrollDone = false;
                        postMsg({ action: 'usageProgress', message: 'Đang kiểm tra mục ' + pick.label + '...' });
                        simulateTap(pick.el);
                        return;
                    }
                    // 2. Scroll down inside Root Settings menu if high-priority targets aren't visible yet
                    if (dialogScrollCount < 2) {
                        dialogScrollCount++;
                        if (scrollDialogContainers(topDlg)) {
                            pushTrace('scroll-root');
                            postMsg({ action: 'usageProgress', message: 'Đang cuộn tìm mục Usage...' });
                            return;
                        }
                    }
                    if (subPicks.length > 0 && Object.keys(triedSubmenuMap).length < 9) {
                        const pick = subPicks[0];
                        triedSubmenuMap[pick.key] = true;
                        if (pick.label) explorerTrail.push(pick.label);
                        pushTrace('sub:' + pick.label);
                        subMenuOpenedAt = now;
                        subScrollDone = false;
                        postMsg({ action: 'usageProgress', message: 'Đang kiểm tra mục ' + pick.label + '...' });
                        simulateTap(pick.el);
                        return;
                    }
                    // Exhausted all Settings menu items
                    pushTrace('root-exhausted');
                } else if (topDlg) {
                    // Inside a Settings sub-page (e.g. < Models, < Giàu Lê, < Application) OR unknown overlay
                    const waitMs = hasVisibleSpinner(topDlg) ? 3800 : 1500;
                    if (subMenuOpenedAt > 0 && (now - subMenuOpenedAt) < waitMs) {
                        return;
                    }
                    if (!subScrollDone && Object.keys(triedSubmenuMap).length > 0) {
                        subScrollDone = true;
                        if (scrollDialogContainers(topDlg)) {
                            pushTrace('scroll-sub');
                            subMenuOpenedAt = now - 1000;
                            return;
                        }
                    }
                    // Look for Back button "<" to return to Root Settings and inspect the next item
                    const backBtn = findDialogBackButton(topDlg);
                    if (backBtn && Object.keys(triedSubmenuMap).length < 9) {
                        backClickedAt = now;
                        escSubCount = 0;
                        if (explorerTrail.length > 0) explorerTrail.pop();
                        pushTrace('back');
                        postMsg({ action: 'usageProgress', message: 'Đang quay lại tìm mục Usage...' });
                        simulateTap(backBtn);
                        return;
                    }
                    if (escSubCount < 2) {
                        escSubCount++;
                        pushTrace('esc-sub');
                        try {
                            document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true, composed: true }));
                        } catch(e) {}
                        clickedSettingsAt = 0;
                        return;
                    }
                    // Dismiss unknown blocking banner via close icon if Escape didn't close it
                    const anyDismiss = findInterstitialDismissButton(topDlg);
                    if (anyDismiss) {
                        dismissedInterstitialAt = now;
                        pushTrace('dismiss-any:' + anyDismiss.label);
                        simulateTap(anyDismiss.el);
                        return;
                    }
                }

                if (clickedSettingsAt > 0 && (now - clickedSettingsAt) < 650) {
                    return;
                }

                const candidates = inspectTopBarCandidates();
                if (candidates.length === 0) {
                    return;
                }

                // Reopen main Settings button if dialog unexpectedly closed while we still have untested candidates
                if (!topDlg && triedCandidateIndex > 0 && rootReopenCount < 3 && Object.keys(triedSubmenuMap).length < 5) {
                    rootReopenCount++;
                    pushTrace('reopen-settings');
                    clickedSettingsAt = now;
                    simulateTap(candidates[0].el);
                    return;
                }

                if (triedCandidateIndex < candidates.length && triedCandidateIndex < 6 && !topDlg) {
                    const picked = candidates[triedCandidateIndex];
                    triedCandidateIndex++;
                    pushTrace('hdr:' + picked.label);
                    clickedSettingsAt = now;
                    dialogScrollCount = 0;
                    subScrollDone = false;
                    subMenuOpenedAt = 0;
                    postMsg({ action: 'usageProgress', message: 'Đang mở cài đặt tài khoản...' });
                    simulateTap(picked.el);
                    return;
                }

                const diagStr = collectFrameDiag();
                if (isTopFrame && document.querySelectorAll('iframe').length > 0) {
                    stopProbe(false);
                    return;
                }
                if (!IS_INTERACTIVE) {
                    postMsg({
                        action: 'usageProbeFailed',
                        message: 'Chưa tự động mở được bảng Usage. Nhấn "Mở Web Gốc" để đồng bộ trực tiếp.',
                        diagnostics: diagStr
                    });
                }
                // Stop active clicking after exhausting all routes, but KEEP snapshotWatchTimer alive!
                stopProbe(false);
            }

            window.__agRunUsageProbe = function(reset) {
                if (closeModalTimer) {
                    clearTimeout(closeModalTimer);
                    closeModalTimer = null;
                }
                if (reset) {
                    capturedCompleted = false;
                    clickedUsageAt = 0;
                    clickedSettingsAt = 0;
                    triedCandidateIndex = 0;
                    dialogScrollCount = 0;
                    subScrollDone = false;
                    triedSubmenuMap = {};
                    explorerTrail = [];
                    navTrace = [];
                    subMenuOpenedAt = 0;
                    backClickedAt = 0;
                    dismissedInterstitialAt = 0;
                    dismissedSignatures = {};
                    escSubCount = 0;
                    rootReopenCount = 0;
                    lastEmittedHash = '';
                    manualPauseUntil = 0;
                }
                if (reset && hadCapturedSnapshotOnce && !IS_INTERACTIVE && getOpenDialogs().length > 0) {
                    closeUsageModalStep(5);
                    setTimeout(function() {
                        attachShadowObservers();
                        if (!snapshotWatchTimer) {
                            snapshotWatchTimer = setInterval(function() {
                                attachShadowObservers();
                                emitIfSnapshotReady(false);
                            }, 240);
                        }
                        if (!emitIfSnapshotReady(true)) {
                            probeActive = true;
                            if (navTimer) clearInterval(navTimer);
                            navTimer = setInterval(probeTick, 200);
                            probeTick();
                        }
                    }, 420);
                    return;
                }
                attachShadowObservers();
                if (!snapshotWatchTimer) {
                    snapshotWatchTimer = setInterval(function() {
                        attachShadowObservers();
                        emitIfSnapshotReady(false);
                    }, 240);
                }
                if (!emitIfSnapshotReady(!!reset)) {
                    if (!probeActive || reset) {
                        probeActive = true;
                        if (navTimer) clearInterval(navTimer);
                        navTimer = setInterval(probeTick, 200);
                        probeTick();
                    }
                }
            };

            const IS_PASSIVE_ONLY = (!IS_INTERACTIVE && !\(autoFlag));
            let passiveDebounce = null;
            function schedulePassiveCheck() {
                if (passiveDebounce) return;
                passiveDebounce = setTimeout(function() {
                    passiveDebounce = null;
                    if (IS_PASSIVE_ONLY) {
                        if (!document.querySelector('[role="dialog"], [aria-modal="true"], dialog, md-dialog')) {
                            return;
                        }
                        attachShadowObservers();
                    }
                    emitIfSnapshotReady(false);
                }, IS_PASSIVE_ONLY ? 700 : 80);
            }
            const obs = new MutationObserver(schedulePassiveCheck);
            if (document.body) {
                obs.observe(document.body, { childList: true, characterData: true, subtree: true });
            }
            if (!IS_PASSIVE_ONLY) {
                attachShadowObservers();
            }
            if (!snapshotWatchTimer && !IS_PASSIVE_ONLY) {
                snapshotWatchTimer = setInterval(function() {
                    attachShadowObservers();
                    emitIfSnapshotReady(false);
                }, 240);
            }

            if (\(autoFlag)) {
                window.__agRunUsageProbe(true);
            }
        })();
        """
    }
}
