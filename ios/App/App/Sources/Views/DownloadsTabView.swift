import SwiftUI
import QuickLook

struct DownloadsTabView: View {
    @ObservedObject var engine: WorkspaceEngine
    @ObservedObject var downloadManager = DownloadManager.shared

    @State private var selectedItemForActions: DownloadItem? = nil
    @State private var renamingItem: DownloadItem? = nil
    @State private var renameFilenameInput: String = ""

    @State private var showDownloadUrlAlert: Bool = false
    @State private var customDownloadUrlInput: String = ""
    @State private var showClearAllAlert: Bool = false

    @State private var shareActivityItems: [Any]? = nil
    @State private var quickLookUrl: URL? = nil

    private let directAntigravityIpaUrl = URL(string: "https://github.com/nhdien07122012/antigravity-app/releases/download/latest/AntigravityMobile.ipa")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    quickActionsSection

                    if !downloadManager.orderedActiveDownloads.isEmpty {
                        activeDownloadsSection
                    }

                    completedFilesSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Tải Về")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                engine.recoverWebViewFromBinaryIfNeeded()
                downloadManager.scanDirectory()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .destructive) {
                        showClearAllAlert = true
                    } label: {
                        Text("Dọn Dẹp")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .disabled(downloadManager.items.isEmpty)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        downloadManager.scanDirectory()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Quét lại thư mục tải về")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        prepareCustomUrlAlert()
                    } label: {
                        Text("Tải Link")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .confirmationDialog(
                selectedItemForActions?.filename ?? "Tùy Chọn Tệp",
                isPresented: Binding(
                    get: { selectedItemForActions != nil },
                    set: { if !$0 { selectedItemForActions = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let item = selectedItemForActions {
                    if item.isIpa {
                        Button("Chia Sẻ Để Sideload (TrollStore / SideStore / AltStore)") {
                            shareFile(item)
                        }
                        Button("Mở Trong Ứng Dụng Tệp (Files)") {
                            shareFile(item)
                        }
                    } else {
                        Button("Xem Nhanh Tệp (Quick Look)") {
                            previewFile(item)
                        }
                        Button("Chia Sẻ Tệp") {
                            shareFile(item)
                        }
                    }
                    Button("Đổi Tên Tệp") {
                        renameFilenameInput = item.filename
                        renamingItem = item
                    }
                    Button("Sao Chép Tên Tệp") {
                        UIPasteboard.general.string = item.filename
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    Button("Xóa Tệp Này Khỏi Máy", role: .destructive) {
                        downloadManager.deleteItem(item)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    Button("Hủy", role: .cancel) {}
                }
            } message: {
                if let item = selectedItemForActions {
                    if item.isIpa {
                        Text("Dung lượng: \(item.fileSize.formattedFileSize) • Sẵn sàng Sideload vào iPhone")
                    } else {
                        Text("Dung lượng: \(item.fileSize.formattedFileSize)")
                    }
                }
            }
            .alert("Đổi Tên Tệp", isPresented: Binding(
                get: { renamingItem != nil },
                set: { if !$0 { renamingItem = nil } }
            )) {
                TextField("Tên tệp mới", text: $renameFilenameInput)
                Button("Lưu") {
                    if let item = renamingItem {
                        _ = downloadManager.renameItem(item, newName: renameFilenameInput)
                    }
                    renamingItem = nil
                }
                Button("Hủy", role: .cancel) { renamingItem = nil }
            } message: {
                Text("Nhập tên mới cho tệp:")
            }
            .alert("Tải Tệp Từ Link Mới", isPresented: $showDownloadUrlAlert) {
                TextField("https://example.com/app.ipa", text: $customDownloadUrlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Bắt Đầu Tải") {
                    let clean = customDownloadUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let url = URL(string: clean) {
                        downloadManager.startDownload(url: url)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Nhập hoặc dán link URL file .ipa, .zip, .deb từ GitHub hoặc web:")
            }
            .alert("Dọn Dẹp Danh Sách Tải Về", isPresented: $showClearAllAlert) {
                Button("Xóa Toàn Bộ", role: .destructive) {
                    downloadManager.clearAll()
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Xóa tất cả tệp đã tải trong thư mục Downloads khỏi thiết bị?")
            }
            .sheet(isPresented: Binding(
                get: { shareActivityItems != nil },
                set: { if !$0 { shareActivityItems = nil } }
            )) {
                if let items = shareActivityItems {
                    ActivityShareSheet(activityItems: items)
                }
            }
            .sheet(isPresented: Binding(
                get: { quickLookUrl != nil },
                set: { if !$0 { quickLookUrl = nil } }
            )) {
                if let url = quickLookUrl {
                    QuickLookPreviewSheet(fileUrl: url)
                }
            }
        }
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TÁC VỤ NHANH")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                actionRow(
                    title: "Tải Antigravity Mobile (Bản Mới Nhất)",
                    subtitle: "Bản phát hành chính thức từ GitHub Releases",
                    symbol: "arrow.down.app.fill",
                    tint: .blue
                ) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    downloadManager.startDownload(url: directAntigravityIpaUrl, customFilename: "AntigravityMobile.ipa")
                }

                Divider().padding(.leading, 56)

                actionRow(
                    title: "Tải Tệp Từ Liên Kết Web / GitHub",
                    subtitle: "Dán link trực tiếp .ipa, .zip, .deb hoặc bất kỳ file nào",
                    symbol: "link.badge.plus",
                    tint: .indigo
                ) {
                    prepareCustomUrlAlert()
                }

                Divider().padding(.leading, 56)

                actionRow(
                    title: "Mở Thư Mục Downloads (Ứng Dụng Tệp)",
                    subtitle: "Truy cập thư mục tải về chuẩn như Safari iPhone",
                    symbol: "folder.fill",
                    tint: .teal
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    shareActivityItems = [downloadManager.downloadsDirectory]
                }
            }
            .flatScrollCard(cornerRadius: 16)
        }
    }

    private func actionRow(title: String, subtitle: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var activeDownloadsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ĐANG TẢI VỀ (\(downloadManager.orderedActiveDownloads.count))")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(downloadManager.orderedActiveDownloads) { active in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.blue)
                        Text(active.filename)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        Button {
                            downloadManager.cancelDownload(id: active.id)
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ProgressView(value: Double(active.progress))
                        .tint(.blue)

                    let percent = Int(active.progress * 100)
                    let detail = active.totalBytesExpected > 0
                        ? "\(active.bytesWritten.formattedFileSize) / \(active.totalBytesExpected.formattedFileSize) (\(percent)%)"
                        : "\(active.bytesWritten.formattedFileSize) đã tải..."
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .flatScrollCard(cornerRadius: 14, tint: .blue)
            }
        }
    }

    private var completedFilesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TỆP ĐÃ TẢI VỀ (\(downloadManager.items.count))")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            if downloadManager.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Chưa có tệp nào được tải về")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Chạm vào link .ipa, .zip, .deb trên web bất kỳ hoặc nhấn Tải Link ở góc trên.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .flatScrollCard(cornerRadius: 16)
            } else {
                ForEach(downloadManager.items) { item in
                    completedFileRow(item)
                }
            }
        }
    }

    private func completedFileRow(_ item: DownloadItem) -> some View {
        HStack(spacing: 12) {
            Button {
                selectedItemForActions = item
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: fileIconName(for: item))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(item.isIpa ? .green : .blue)
                        .frame(width: 40, height: 40)
                        .background((item.isIpa ? Color.green : Color.blue).opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.filename)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(item.fileSize.formattedFileSize) • \(item.downloadDate.relativeDisplay)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                shareFile(item)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(item.isIpa ? .green : .blue)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Chia sẻ tệp")
        }
        .padding(14)
        .flatScrollCard(cornerRadius: 14, tint: item.isIpa ? .green : nil)
    }

    private func fileIconName(for item: DownloadItem) -> String {
        if item.isIpa { return "shippingbox.fill" }
        let lower = item.filename.lowercased()
        if lower.hasSuffix(".zip") || lower.hasSuffix(".rar") || lower.hasSuffix(".7z") {
            return "doc.zipper"
        }
        return "doc.fill"
    }

    private func prepareCustomUrlAlert() {
        let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        customDownloadUrlInput = clip.hasPrefix("http") ? clip : ""
        showDownloadUrlAlert = true
    }

    private func shareFile(_ item: DownloadItem) {
        let fileUrl = downloadManager.getFileUrl(for: item)
        guard FileManager.default.fileExists(atPath: fileUrl.path) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        shareActivityItems = [fileUrl]
    }

    private func previewFile(_ item: DownloadItem) {
        let fileUrl = downloadManager.getFileUrl(for: item)
        guard FileManager.default.fileExists(atPath: fileUrl.path) else { return }
        quickLookUrl = fileUrl
    }
}

// MARK: - Native UIKit Share & QuickLook Wrappers
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let fileUrl: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(fileUrl: fileUrl)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let fileUrl: URL

        init(fileUrl: URL) {
            self.fileUrl = fileUrl
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileUrl as NSURL
        }
    }
}
