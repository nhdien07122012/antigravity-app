import Foundation
import UIKit

// MARK: - App Root Tabs (Max 5 Tabs per Apple iOS 26 Liquid Glass Guidelines)
enum AppTab: String, CaseIterable, Identifiable {
    case workspace
    case projects
    case usage
    case downloads
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workspace: return "Không Gian"
        case .projects: return "Dự Án"
        case .usage: return "Hạn Mức"
        case .downloads: return "Tải Về"
        case .settings: return "Cài Đặt"
        }
    }

    var symbolName: String {
        switch self {
        case .workspace: return "sparkles"
        case .projects: return "square.grid.2x2"
        case .usage: return "speedometer"
        case .downloads: return "arrow.down.circle"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - Remote Feed Native UI Models & Time Localizer
struct RemoteConversationItem: Codable, Identifiable, Equatable {
    var id: String
    var domId: String
    var title: String
    var timeText: String
    var subtitle: String?
    var isBusy: Bool
    var sectionTitle: String
}

struct RemoteConversationSection: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var kind: String // "pinned", "project", "conversations"
    var hasNewButton: Bool
    var items: [RemoteConversationItem]
}

struct RemoteFeedSnapshot: Codable, Equatable {
    var hostName: String
    var isHostOnline: Bool
    var availableHosts: [String]
    var isInChatView: Bool
    var activeChatTitle: String?
    var sections: [RemoteConversationSection]
    var updatedAt: Date
}

enum RemoteFeedFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case pinned = "Đã ghim"
    case projects = "Dự án"
    case conversations = "Hội thoại"

    var id: String { rawValue }
}

enum RemoteTimeLocalizer {
    static func localize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()

        if lower == "now" || lower == "just now" || lower == "vừa xong" {
            return "Vừa xong"
        }

        let rules: [(String, String)] = [
            ("^(\\d+)\\s*s(?:ec(?:s|onds?)?)?$", "$1giây"),
            ("^(\\d+)\\s*m(?:in(?:s|utes?)?)?$", "$1ph"),
            ("^(\\d+)\\s*h(?:r|rs|ours?)?$", "$1g"),
            ("^(\\d+)\\s*d(?:ays?)?$", "$1ngày"),
            ("^(\\d+)\\s*w(?:k|ks|eeks?)?$", "$1tuần"),
            ("^(\\d+)\\s*mo(?:nths?)?$", "$1tháng"),
            ("^(\\d+)\\s*y(?:r|rs|ears?)?$", "$1năm")
        ]

        for (pattern, template) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
                return regex.stringByReplacingMatches(in: lower, options: [], range: match.range, withTemplate: template)
            }
        }
        return trimmed
    }
}

// MARK: - Data Models
struct RemoteWorkspace: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var url: String
    var sessionId: String?
    var accountEmail: String?
    var sessionIndex: String? = nil
    var isAccountExplicitlySelected: Bool? = nil
    var colorHex: String
}

// MARK: - Workspace Persistence & Google Session URL Store
final class WorkspaceStore {
    static let shared = WorkspaceStore()
    private let keyWorkspaces = "ag_remote_workspaces"
    private let keyActiveId = "ag_active_workspace_id"

    static let defaultWorkspace = RemoteWorkspace(
        id: "ws_default",
        name: "antigravity-app",
        url: "https://antigravity.google.com",
        sessionId: nil,
        accountEmail: nil,
        sessionIndex: nil,
        isAccountExplicitlySelected: false,
        colorHex: "#2563EB"
    )

    func getWorkspaces() -> [RemoteWorkspace] {
        if let data = UserDefaults.standard.data(forKey: keyWorkspaces),
           var list = try? JSONDecoder().decode([RemoteWorkspace].self, from: data), !list.isEmpty {
            var changed = false
            for i in 0..<list.count {
                let lower = list[i].url.lowercased()
                if lower.contains("3a713708-cef0-49ba-b842-af9504802f6a-v2") || lower.contains(".ipa") || lower.contains("/releases/download/") {
                    list[i].url = "https://antigravity.google.com"
                    list[i].sessionId = nil
                    changed = true
                }
            }
            if changed {
                saveWorkspaces(list)
            }
            return list
        }
        return [WorkspaceStore.defaultWorkspace]
    }

    func saveWorkspaces(_ list: [RemoteWorkspace]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: keyWorkspaces)
        }
    }

    func getActiveWorkspaceId() -> String {
        return UserDefaults.standard.string(forKey: keyActiveId) ?? WorkspaceStore.defaultWorkspace.id
    }

    func setActiveWorkspaceId(_ id: String) {
        UserDefaults.standard.set(id, forKey: keyActiveId)
    }

    func extractSessionIndex(from url: URL) -> String? {
        let path = url.path
        if let match = path.range(of: "^/u/([0-9]+)(?:/|$)", options: .regularExpression) {
            let digits = String(path[match])
                .replacingOccurrences(of: "/u/", with: "")
                .replacingOccurrences(of: "/", with: "")
            if !digits.isEmpty { return digits }
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems {
            for item in items {
                if item.name.lowercased() == "authuser",
                   let val = item.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !val.isEmpty,
                   val.range(of: "^[0-9]+$", options: .regularExpression) != nil {
                    return val
                }
                if item.name == "continue",
                   let contStr = item.value,
                   let contUrl = URL(string: contStr),
                   let nested = extractSessionIndex(from: contUrl) {
                    return nested
                }
            }
        }
        return nil
    }

    func extractEmailHint(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return nil }
        for item in items {
            let nameLower = item.name.lowercased()
            if nameLower == "email" || nameLower == "login_hint" || nameLower == "authuser" {
                if let val = item.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                   val.contains("@"), val.contains(".") {
                    return val
                }
            }
        }
        return nil
    }

    func applySessionIndex(_ sessionIndex: String?, accountEmail: String?, clearEmail: Bool = false, to rawUrl: String) -> String {
        let clean = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: clean) else { return clean }
        let host = (components.host ?? "").lowercased()

        if host.contains("accounts.google.") {
            var items = components.queryItems ?? []
            if clearEmail {
                items.removeAll { $0.name.lowercased() == "email" }
            } else if let email = accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
                items.removeAll { $0.name.lowercased() == "email" }
                items.append(URLQueryItem(name: "Email", value: email))
            }
            for i in 0..<items.count {
                if items[i].name == "continue", let contVal = items[i].value {
                    items[i].value = applySessionIndex(sessionIndex, accountEmail: accountEmail, clearEmail: clearEmail, to: contVal)
                }
            }
            components.queryItems = items.isEmpty ? nil : items
            return components.string ?? clean
        }

        if host.contains("antigravity.google.") {
            var path = components.path
            if let sIdx = sessionIndex?.trimmingCharacters(in: .whitespacesAndNewlines) {
                if let uRange = path.range(of: "^/u/[0-9]+(?=/|$)", options: .regularExpression) {
                    path.removeSubrange(uRange)
                }
                if path.isEmpty { path = "/" }
                if !path.hasPrefix("/") { path = "/" + path }

                if !sIdx.isEmpty && sIdx != "0" && sIdx.range(of: "^[0-9]+$", options: .regularExpression) != nil {
                    path = "/u/\(sIdx)\(path)"
                }
                components.path = path
            }

            if var items = components.queryItems {
                items.removeAll { $0.name.lowercased() == "authuser" }
                components.queryItems = items.isEmpty ? nil : items
            }
            return components.string ?? clean
        }

        return clean
    }

    func cleanContinueTargetUrl(from rawUrl: String) -> String {
        let clean = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let components = URLComponents(string: clean),
           (components.host ?? "").lowercased().contains("accounts.google."),
           let contVal = components.queryItems?.first(where: { $0.name == "continue" })?.value,
           !contVal.isEmpty {
            return applySessionIndex("0", accountEmail: nil, clearEmail: true, to: contVal)
        }
        return applySessionIndex("0", accountEmail: nil, clearEmail: true, to: clean)
    }

    func parseGoogleRemoteUrl(_ rawUrl: String) -> (url: String, sessionId: String?, email: String?, sessionIndex: String?, suggestedName: String) {
        let clean = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        var sessionId: String? = nil
        var email: String? = nil
        var sessionIndex: String? = nil
        var suggestedName = "Dự án mới"

        if let parsedUrl = URL(string: clean) {
            sessionIndex = extractSessionIndex(from: parsedUrl)
            email = extractEmailHint(from: parsedUrl)
        }

        if let components = URLComponents(string: clean) {
            if let items = components.queryItems {
                for item in items {
                    if item.name == "Email" && email == nil {
                        email = item.value
                    } else if item.name == "continue" {
                        if let cont = item.value, let match = cont.range(of: "/r/([a-zA-Z0-9\\-_]+)", options: .regularExpression) {
                            let sub = String(cont[match])
                            sessionId = sub.replacingOccurrences(of: "/r/", with: "")
                        }
                    }
                }
            }
        }

        if sessionId == nil {
            if let match = clean.range(of: "/r/([a-zA-Z0-9\\-_]+)", options: .regularExpression) {
                let sub = String(clean[match])
                sessionId = sub.replacingOccurrences(of: "/r/", with: "")
            }
        }

        if let sid = sessionId {
            let prefix = sid.prefix(8)
            suggestedName = "Dự án (\(prefix))"
        }

        return (clean, sessionId, email, sessionIndex, suggestedName)
    }
}

// MARK: - Formatting Extensions
extension Int64 {
    var formattedFileSize: String {
        guard self > 0 else { return "0 KB" }
        let bcf = ByteCountFormatter()
        bcf.allowedUnits = [.useAll]
        bcf.countStyle = .file
        return bcf.string(fromByteCount: self)
    }
}

extension Date {
    var relativeDisplay: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        if Calendar.current.isDateInToday(self) {
            df.dateFormat = "'Hôm nay,' HH:mm"
        } else if Calendar.current.isDateInYesterday(self) {
            df.dateFormat = "'Hôm qua,' HH:mm"
        } else {
            df.dateFormat = "dd/MM/yyyy HH:mm"
        }
        return df.string(from: self)
    }
}

// MARK: - Download Item & Safari-Style Download Manager
struct DownloadItem: Codable, Identifiable, Equatable {
    var id: String
    var url: String
    var filename: String
    var fileSize: Int64
    var downloadDate: Date
    var isIpa: Bool {
        return filename.lowercased().hasSuffix(".ipa")
    }
}

final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    private let keyDownloads = "ag_downloaded_items_v3"
    @Published private(set) var items: [DownloadItem] = []

    struct ActiveDownload: Identifiable {
        var id: String
        var url: URL
        var filename: String
        var task: URLSessionDownloadTask
        var progress: Float
        var bytesWritten: Int64
        var totalBytesExpected: Int64
    }

    @Published private(set) var activeDownloads: [String: ActiveDownload] = [:]

    var orderedActiveDownloads: [ActiveDownload] {
        activeDownloads.values.sorted { $0.filename < $1.filename }
    }

    var onDownloadsUpdated: (() -> Void)?
    var onActiveCountChanged: ((Int) -> Void)?

    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    var downloadsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }

    override init() {
        super.init()
        loadItems()
        scanDirectory()
    }

    func loadItems() {
        if let data = UserDefaults.standard.data(forKey: keyDownloads),
           let list = try? JSONDecoder().decode([DownloadItem].self, from: data) {
            self.items = list
        }
    }

    func saveItems() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: keyDownloads)
        }
    }

    func scanDirectory() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var foundItems: [DownloadItem] = []
        var existingNames = Set<String>()

        if let contents = try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) {
            for fileUrl in contents {
                let name = fileUrl.lastPathComponent
                if name.hasPrefix(".") { continue }
                existingNames.insert(name)
                let attrs = try? fm.attributesOfItem(atPath: fileUrl.path)
                let size = (attrs?[.size] as? Int64) ?? 0
                let date = (attrs?[.modificationDate] as? Date) ?? Date()

                if let existing = items.first(where: { $0.filename == name }) {
                    foundItems.append(DownloadItem(id: existing.id, url: existing.url, filename: name, fileSize: size > 0 ? size : existing.fileSize, downloadDate: existing.downloadDate))
                } else {
                    foundItems.append(DownloadItem(id: UUID().uuidString, url: "", filename: name, fileSize: size, downloadDate: date))
                }
            }
        }

        if let rootContents = try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) {
            for fileUrl in rootContents {
                let name = fileUrl.lastPathComponent
                if name.hasPrefix(".") || name == "Downloads" { continue }
                if name.lowercased().hasSuffix(".ipa") || name.lowercased().hasSuffix(".zip") {
                    if !existingNames.contains(name) {
                        existingNames.insert(name)
                        let attrs = try? fm.attributesOfItem(atPath: fileUrl.path)
                        let size = (attrs?[.size] as? Int64) ?? 0
                        let date = (attrs?[.modificationDate] as? Date) ?? Date()
                        foundItems.append(DownloadItem(id: UUID().uuidString, url: "", filename: name, fileSize: size, downloadDate: date))
                    }
                }
            }
        }

        foundItems.sort(by: { $0.downloadDate > $1.downloadDate })
        self.items = foundItems
        saveItems()
        onDownloadsUpdated?()
    }

    func getFileUrl(for item: DownloadItem) -> URL {
        let inDownloads = downloadsDirectory.appendingPathComponent(item.filename)
        if FileManager.default.fileExists(atPath: inDownloads.path) {
            return inDownloads
        }
        let inDocs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(item.filename)
        if FileManager.default.fileExists(atPath: inDocs.path) {
            return inDocs
        }
        return inDownloads
    }

    func startDownload(url: URL, customFilename: String? = nil) {
        let id = UUID().uuidString
        var rawName = customFilename ?? url.lastPathComponent
        if rawName.isEmpty || rawName == "/" {
            rawName = "file_\(Int(Date().timeIntervalSince1970))"
            if url.absoluteString.lowercased().contains(".ipa") {
                rawName += ".ipa"
            }
        }
        if let qIdx = rawName.firstIndex(of: "?") {
            rawName = String(rawName[..<qIdx])
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("application/octet-stream, */*", forHTTPHeaderField: "Accept")

        let task = urlSession.downloadTask(with: request)
        let active = ActiveDownload(
            id: id,
            url: url,
            filename: rawName,
            task: task,
            progress: 0.0,
            bytesWritten: 0,
            totalBytesExpected: 0
        )
        activeDownloads[id] = active
        task.resume()

        onDownloadsUpdated?()
        onActiveCountChanged?(activeDownloads.count)
    }

    func cancelDownload(id: String) {
        if let active = activeDownloads[id] {
            active.task.cancel()
            activeDownloads.removeValue(forKey: id)
            onDownloadsUpdated?()
            onActiveCountChanged?(activeDownloads.count)
        }
    }

    func deleteItem(_ item: DownloadItem) {
        let url = getFileUrl(for: item)
        try? FileManager.default.removeItem(at: url)
        items.removeAll(where: { $0.id == item.id })
        saveItems()
        onDownloadsUpdated?()
    }

    func renameItem(_ item: DownloadItem, newName: String) -> Bool {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return false }
        var targetName = cleanName
        if item.isIpa && !targetName.lowercased().hasSuffix(".ipa") {
            targetName += ".ipa"
        }

        let oldUrl = getFileUrl(for: item)
        let newUrl = downloadsDirectory.appendingPathComponent(targetName)
        do {
            try FileManager.default.moveItem(at: oldUrl, to: newUrl)
            if let idx = items.firstIndex(where: { $0.id == item.id }) {
                items[idx].filename = targetName
                saveItems()
                onDownloadsUpdated?()
            }
            return true
        } catch {
            return false
        }
    }

    func clearAll() {
        for item in items {
            let url = getFileUrl(for: item)
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll()
        saveItems()
        onDownloadsUpdated?()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let entry = activeDownloads.first(where: { $0.value.task == downloadTask }) else { return }
        let id = entry.key
        let progress = totalBytesExpectedToWrite > 0 ? Float(totalBytesWritten) / Float(totalBytesExpectedToWrite) : 0.0

        activeDownloads[id]?.progress = progress
        activeDownloads[id]?.bytesWritten = totalBytesWritten
        activeDownloads[id]?.totalBytesExpected = totalBytesExpectedToWrite
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let entry = activeDownloads.first(where: { $0.value.task == downloadTask }) else { return }
        let active = entry.value
        let fm = FileManager.default

        var destUrl = downloadsDirectory.appendingPathComponent(active.filename)
        var counter = 1
        let baseName = (active.filename as NSString).deletingPathExtension
        let ext = (active.filename as NSString).pathExtension
        while fm.fileExists(atPath: destUrl.path) {
            let altName = ext.isEmpty ? "\(baseName)_\(counter)" : "\(baseName)_\(counter).\(ext)"
            destUrl = downloadsDirectory.appendingPathComponent(altName)
            counter += 1
        }

        do {
            try fm.moveItem(at: location, to: destUrl)
            let attrs = try fm.attributesOfItem(atPath: destUrl.path)
            let size = (attrs[.size] as? Int64) ?? 0

            let newItem = DownloadItem(
                id: UUID().uuidString,
                url: active.url.absoluteString,
                filename: destUrl.lastPathComponent,
                fileSize: size,
                downloadDate: Date()
            )

            DispatchQueue.main.async {
                self.items.insert(newItem, at: 0)
                self.activeDownloads.removeValue(forKey: active.id)
                self.saveItems()
                self.onDownloadsUpdated?()
                self.onActiveCountChanged?(self.activeDownloads.count)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } catch {
            DispatchQueue.main.async {
                self.activeDownloads.removeValue(forKey: active.id)
                self.onDownloadsUpdated?()
                self.onActiveCountChanged?(self.activeDownloads.count)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let task = task as? URLSessionDownloadTask,
              let entry = activeDownloads.first(where: { $0.value.task == task }) else { return }
        DispatchQueue.main.async {
            self.activeDownloads.removeValue(forKey: entry.key)
            self.onDownloadsUpdated?()
            self.onActiveCountChanged?(self.activeDownloads.count)
        }
    }
}
