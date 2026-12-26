import SwiftUI

struct SettingsTabView: View {
    @ObservedObject var engine: WorkspaceEngine

    @State private var showRenameActiveAlert = false
    @State private var renameActiveInput = ""
    @State private var showUpdateUrlAlert = false
    @State private var updateUrlInput = ""
    @State private var showClearCacheConfirm = false

    private var appVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    }

    private var buildNumberString: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "36"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    notificationsAndSyncSection
                    accountSection
                    displayAndZoomSection
                    workspaceSection
                    systemSection
                    versionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Cài Đặt")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Đổi Tên Dự Án Hiện Tại", isPresented: $showRenameActiveAlert) {
                TextField("Tên dự án", text: $renameActiveInput)
                Button("Lưu") {
                    if let ws = engine.activeWorkspace {
                        engine.renameWorkspace(ws, newName: renameActiveInput)
                    }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Nhập tên mới cho không gian làm việc đang mở:")
            }
            .alert("Cập Nhật Liên Kết Dự Án", isPresented: $showUpdateUrlAlert) {
                TextField("https://antigravity.google.com/...", text: $updateUrlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Cập Nhật & Tải Lại") {
                    if let ws = engine.activeWorkspace {
                        engine.updateWorkspaceUrl(ws, newUrl: updateUrlInput)
                    }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Nhập hoặc dán link Google Antigravity Remote mới:")
            }
            .alert("Xóa Dữ Liệu Cache & Đăng Xuất", isPresented: $showClearCacheConfirm) {
                Button("Xóa & Làm Mới", role: .destructive) {
                    engine.clearCacheAndReload()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Thao tác này sẽ xóa toàn bộ bộ nhớ đệm WebKit và đặt lại thông tin phiên Google đã lưu.")
            }
        }
    }

    private var notificationsAndSyncSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("THÔNG BÁO & ĐỒNG BỘ NGẦM")

            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { engine.notificationsEnabled },
                    set: { engine.setNotificationsEnabled($0) }
                )) {
                    rowTitle(
                        title: "Thông Báo Khi Hoàn Thành",
                        subtitle: "Báo chuông và biểu ngữ theo tên dự án khi AI trả lời xong",
                        symbol: "bell.badge.fill",
                        tint: .blue
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                Toggle(isOn: Binding(
                    get: { engine.autoSyncEnabled },
                    set: { engine.setAutoSyncEnabled($0) }
                )) {
                    rowTitle(
                        title: "Tự Đồng Bộ Khi Quay Lại App",
                        subtitle: "Tự động đồng bộ WebView khi quay lại sau khi chạy nền",
                        symbol: "arrow.triangle.2.circlepath",
                        tint: .indigo
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                HStack(spacing: 12) {
                    let isDenied = (engine.notificationAuthStatus == .denied)
                    Image(systemName: isDenied ? "bell.slash.fill" : "checkmark.shield.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isDenied ? .orange : .green)
                        .frame(width: 34, height: 34)
                        .background((isDenied ? Color.orange : Color.green).opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isDenied ? "Quyền Thông Báo iOS Đang Tắt" : "Quyền Thông Báo iOS Đã Sẵn Sàng")
                            .font(.subheadline.weight(.semibold))
                        Text(isDenied
                             ? "Bấm Mở Cài Đặt để cho phép iPhone hiện biểu ngữ khi thoát ra ngoài."
                             : "Hoạt động khi mở app, thu nhỏ ra màn hình chính hoặc khóa máy (không vuốt tắt hẳn app).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if isDenied, let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                        Button("Mở Cài Đặt") {
                            UIApplication.shared.open(settingsUrl)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: "Thử Nghiệm Chuông & Biểu Ngữ Ngay",
                    subtitle: "Kiểm tra thông báo nổi theo tên dự án hiện tại",
                    symbol: "bell.and.waves.left.and.right.fill",
                    tint: .green
                ) {
                    engine.triggerTestNotification()
                }
            }
            .flatScrollCard(cornerRadius: 16)
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("TÀI KHOẢN GOOGLE")

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 34, height: 34)
                        .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tài Khoản Đang Kết Nối")
                            .font(.subheadline.weight(.semibold))
                        Text(engine.activeAccountDisplay)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: "Chuyển Tài Khoản Google",
                    subtitle: "Mở Google AccountChooser và lưu cố định tài khoản mới",
                    symbol: "person.2.badge.gearshape.fill",
                    tint: .orange
                ) {
                    engine.navigateToGoogleLogin()
                }
            }
            .flatScrollCard(cornerRadius: 16)
        }
    }

    private var displayAndZoomSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("HIỂN THỊ LIQUID GLASS & THU PHÓNG")

            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { engine.remoteUiEnabled },
                    set: { engine.setRemoteUiEnabled($0) }
                )) {
                    rowTitle(
                        title: "Giao Diện Remote Native",
                        subtitle: "Hiển thị danh sách dự án & hội thoại gọn chuẩn iOS 26 (tắt để dùng web gốc)",
                        symbol: "rectangle.on.rectangle.angled",
                        tint: .blue
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                Toggle(isOn: Binding(
                    get: { engine.tabBarAutoMinimize },
                    set: { engine.setTabBarAutoMinimize($0) }
                )) {
                    rowTitle(
                        title: "Thu Nhỏ Thanh Tab Khi Cuộn",
                        subtitle: "Tối đa hóa không gian hiển thị khi cuộn trên iOS 26+",
                        symbol: "dock.rectangle",
                        tint: .cyan
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: engine.isFullscreen ? "Thoát Chế Độ Toàn Màn Hình" : "Mở Chế Độ Toàn Màn Hình",
                    subtitle: "Ẩn thanh điều hướng và thanh tab khi làm việc tập trung",
                    symbol: "arrow.up.left.and.arrow.down.right",
                    tint: .purple
                ) {
                    engine.selectedTab = .workspace
                    engine.toggleFullscreen()
                }

                Divider().padding(.leading, 56)

                HStack(spacing: 12) {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 34, height: 34)
                        .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tỷ Lệ Thu Phóng Trang Web")
                            .font(.subheadline.weight(.semibold))
                        Text("\(Int(engine.currentZoom * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            engine.adjustZoom(by: -0.1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.caption.weight(.bold))
                                .frame(width: 32, height: 30)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            engine.setZoom(1.0)
                        } label: {
                            Text("100%")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            engine.adjustZoom(by: 0.1)
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                                .frame(width: 32, height: 30)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .flatScrollCard(cornerRadius: 16)
        }
    }

    private var workspaceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("KHÔNG GIAN & TẢI VỀ")

            VStack(spacing: 0) {
                settingsActionRow(
                    title: "Quét Mã QR Thêm / Chuyển Dự Án",
                    subtitle: "Mở camera quét QR hoặc dán link Antigravity Remote",
                    symbol: "qrcode.viewfinder",
                    tint: .blue
                ) {
                    engine.isPresentingQRScanner = true
                }

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: "Đổi Tên Dự Án Hiện Tại",
                    subtitle: engine.activeWorkspace?.name ?? "Dự Án Antigravity",
                    symbol: "pencil",
                    tint: .teal
                ) {
                    renameActiveInput = engine.activeWorkspace?.name ?? ""
                    showRenameActiveAlert = true
                }

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: "Cập Nhật Liên Kết Dự Án",
                    subtitle: engine.activeWorkspace?.url ?? "https://antigravity.google.com",
                    symbol: "link",
                    tint: .indigo
                ) {
                    updateUrlInput = engine.activeWorkspace?.url ?? ""
                    showUpdateUrlAlert = true
                }

                Divider().padding(.leading, 56)

                settingsActionRow(
                    title: "Mở Trình Quản Lý Tải Về & IPA",
                    subtitle: "Quản lý tệp đã tải và chia sẻ file IPA để Sideload",
                    symbol: "arrow.down.circle.fill",
                    tint: .green
                ) {
                    engine.openDownloadsTab()
                }
            }
            .flatScrollCard(cornerRadius: 16)
        }
    }

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("HỆ THỐNG")

            settingsActionRow(
                title: "Xóa Cache & Đặt Lại Phiên Đăng Nhập",
                subtitle: "Làm sạch cookie WebKit và reset liên kết tài khoản",
                symbol: "trash.fill",
                tint: .red
            ) {
                showClearCacheConfirm = true
            }
            .flatScrollCard(cornerRadius: 16, tint: .red)
        }
    }

    private var versionFooter: some View {
        VStack(spacing: 4) {
            Text("Antigravity Mobile")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Phiên bản v\(appVersionString) (Build \(buildNumberString))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func rowTitle(title: String, subtitle: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func settingsActionRow(title: String, subtitle: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                rowTitle(title: title, subtitle: subtitle, symbol: symbol, tint: tint)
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
}
