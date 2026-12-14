import SwiftUI

struct LiquidGlassRootView: View {
    @ObservedObject var engine: WorkspaceEngine
    @ObservedObject var downloadManager = DownloadManager.shared

    var body: some View {
        ZStack(alignment: .top) {
            // Keep background Usage probe WebView alive at full alpha inside active Window behind solid shield
            QuotaProbeHostView(controller: UsageQuotaService.shared.probeHostController)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Color(uiColor: .systemBackground)
                .opacity(0.996)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            TabView(selection: $engine.selectedTab) {
                Tab(AppTab.workspace.title, systemImage: AppTab.workspace.symbolName, value: AppTab.workspace) {
                    WorkspaceTabView(engine: engine)
                }

                Tab(AppTab.projects.title, systemImage: AppTab.projects.symbolName, value: AppTab.projects) {
                    ProjectsTabView(engine: engine)
                }

                Tab(AppTab.usage.title, systemImage: AppTab.usage.symbolName, value: AppTab.usage) {
                    UsageTabView(engine: engine)
                }

                Tab(AppTab.downloads.title, systemImage: AppTab.downloads.symbolName, value: AppTab.downloads) {
                    DownloadsTabView(engine: engine)
                }
                .badge(downloadManager.activeDownloads.count)

                Tab(AppTab.settings.title, systemImage: AppTab.settings.symbolName, value: AppTab.settings) {
                    SettingsTabView(engine: engine)
                }
            }
            .liquidGlassTabBarMinimize(engine.tabBarAutoMinimize)
            .onChange(of: engine.selectedTab) { _, newTab in
                if newTab == .usage {
                    UsageQuotaService.shared.onUsageTabSelected(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, trigger: .tabSwitch)
                }
            }

            if let toast = engine.activeToast {
                toastOverlay(toast)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(99)
            }
        }
        .fullScreenCover(isPresented: $engine.isPresentingQRScanner) {
            QRScannerView { scannedUrl in
                engine.handleScannedWorkspace(url: scannedUrl, customName: nil)
            }
        }
        .alert("Tải Tệp Về", isPresented: Binding(
            get: { engine.pendingDownloadPrompt != nil },
            set: { if !$0 { engine.pendingDownloadPrompt = nil } }
        )) {
            Button("Tải Về") {
                engine.confirmPendingDownload()
            }
            Button("Hủy", role: .cancel) {
                engine.pendingDownloadPrompt = nil
            }
        } message: {
            if let prompt = engine.pendingDownloadPrompt {
                Text("Bạn có muốn tải về \"\(prompt.filename)\" không?")
            }
        }
        .alert("Đang Bắt Đầu Tải Tệp", isPresented: Binding(
            get: { engine.startedDownloadFilename != nil },
            set: { if !$0 { engine.startedDownloadFilename = nil } }
        )) {
            Button("Mở Trình Quản Lý Tải Về") {
                engine.startedDownloadFilename = nil
                engine.openDownloadsTab()
            }
            Button("Đóng", role: .cancel) {
                engine.startedDownloadFilename = nil
            }
        } message: {
            if let name = engine.startedDownloadFilename {
                Text("Tệp \"\(name)\" đang được tải ngầm. Bạn có thể chuyển sang tab Tải Về để theo dõi tiến trình.")
            }
        }
        .alert("Phiên Kết Nối Hết Hạn (Lỗi 403)", isPresented: $engine.showAccessDeniedAlert) {
            Button("Quét Mã QR Mới") {
                engine.isPresentingQRScanner = true
            }
            Button("Đăng Nhập Google") {
                engine.navigateToGoogleLogin()
            }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Phiên làm việc này đã kết thúc trên máy chủ hoặc tài khoản cần cấp lại quyền truy cập. Bạn có muốn quét mã QR mới hoặc đăng nhập lại Google?")
        }
        .alert("Đã Xóa Dữ Liệu Cache", isPresented: $engine.showCacheClearedAlert) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Bộ nhớ đệm và các phiên lưu cũ đã được làm mới thành công.")
        }
    }

    private func toastOverlay(_ toast: ToastBannerItem) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            engine.dismissToast()
            engine.selectedTab = .workspace
        } label: {
            HStack(spacing: 12) {
                Image(systemName: toast.symbolName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(toast.tintColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(toast.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(toast.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 440)
            .liquidGlassSurface(cornerRadius: 24, tint: toast.tintColor, interactive: true)
        }
        .buttonStyle(.plain)
    }
}
