import SwiftUI
import WebKit

// MARK: - Minimalist Arch Logo Shape (Zero Emoji)
private struct AntigravityArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: w * 0.14, y: h * 0.88))
        path.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.12),
            control1: CGPoint(x: w * 0.30, y: h * 0.55),
            control2: CGPoint(x: w * 0.38, y: h * 0.12)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.86, y: h * 0.88),
            control1: CGPoint(x: w * 0.62, y: h * 0.12),
            control2: CGPoint(x: w * 0.70, y: h * 0.55)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.68, y: h * 0.88),
            control1: CGPoint(x: w * 0.78, y: h * 0.88),
            control2: CGPoint(x: w * 0.74, y: h * 0.88)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.38),
            control1: CGPoint(x: w * 0.61, y: h * 0.64),
            control2: CGPoint(x: w * 0.56, y: h * 0.38)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.32, y: h * 0.88),
            control1: CGPoint(x: w * 0.44, y: h * 0.38),
            control2: CGPoint(x: w * 0.39, y: h * 0.64)
        )
        path.closeSubpath()
        return path
    }
}

struct WorkspaceTabView: View {
    @ObservedObject var engine: WorkspaceEngine

    @State private var searchText: String = ""
    @State private var isSearching: Bool = false
    @State private var selectedFilter: RemoteFeedFilter = .all

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                KeepAliveWebContainerView(controller: engine.containerViewController)
                    .ignoresSafeArea(.container, edges: engine.isFullscreen ? [.bottom] : [])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if engine.shouldShowRemoteHome {
                    RemoteWorkspaceHomeView(
                        engine: engine,
                        searchText: $searchText,
                        isSearching: $isSearching,
                        selectedFilter: $selectedFilter
                    )
                    .transition(.opacity)
                }

                if engine.isFullscreen {
                    Button {
                        engine.toggleFullscreen()
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .liquidGlassCircle(tint: .blue, interactive: true)
                    .accessibilityLabel("Thoát toàn màn hình")
                    .padding(.trailing, 16)
                    .padding(.bottom, 16)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .navigationTitle(engine.shouldShowRemoteHome ? "" : (engine.activeWorkspace?.name ?? "Không Gian"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(engine.isFullscreen ? .hidden : .visible, for: .navigationBar)
            .toolbar(
                (engine.isFullscreen || (engine.remoteUiEnabled && engine.isViewingConversation && !engine.isOnGoogleAuthPage))
                    ? .hidden
                    : .visible,
                for: .tabBar
            )
            .toolbar {
                if engine.shouldShowRemoteHome {
                    remoteHomeToolbar
                } else if engine.remoteUiEnabled && !engine.isOnGoogleAuthPage {
                    remoteConversationToolbar
                } else {
                    classicWebToolbar
                }
            }
        }
    }

    // MARK: - Remote Home Single-Tier Liquid Glass Toolbar
    @ToolbarContentBuilder
    private var remoteHomeToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            AntigravityArchShape()
                .fill(
                    LinearGradient(
                        colors: [Color.cyan, Color.blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 24, height: 24)
                .accessibilityLabel("Antigravity")
        }

        ToolbarItem(placement: .principal) {
            Menu {
                Section("Không Gian & Dự Án") {
                    ForEach(engine.workspaces) { ws in
                        Button {
                            engine.switchWorkspace(to: ws.id, jumpToWorkspaceTab: true)
                        } label: {
                            if ws.id == engine.activeWorkspaceId {
                                Label(ws.name, systemImage: "checkmark")
                            } else {
                                Label(ws.name, systemImage: "laptopcomputer")
                            }
                        }
                    }
                }

                Divider()

                Button {
                    engine.isPresentingQRScanner = true
                } label: {
                    Label("Quét Mã QR Dự Án Mới", systemImage: "qrcode.viewfinder")
                }

                Button {
                    engine.navigateToGoogleLogin()
                } label: {
                    Label("Chuyển Tài Khoản Google", systemImage: "person.crop.circle")
                }

                Button {
                    engine.setRemoteUiEnabled(false)
                } label: {
                    Label("Mở Chế Độ Web Gốc", systemImage: "globe")
                }
            } label: {
                HStack(spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "laptopcomputer")
                            .font(.subheadline.weight(.semibold))
                        Circle()
                            .fill((engine.remoteFeed?.isHostOnline ?? true) ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                            .offset(x: 2, y: -1)
                    }
                    Text(engine.remoteHostDisplayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
            }
            .accessibilityLabel("Chọn thiết bị Remote")
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Section("Lọc Danh Sách") {
                    ForEach(RemoteFeedFilter.allCases) { filter in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedFilter = filter
                            }
                        } label: {
                            if selectedFilter == filter {
                                Label(filter.rawValue, systemImage: "checkmark")
                            } else {
                                Label(filter.rawValue, systemImage: "line.3.horizontal.decrease")
                            }
                        }
                    }
                }

                Divider()

                Button {
                    engine.refreshRemoteFeed(clickWebRefresh: true)
                } label: {
                    Label("Làm Mới Danh Sách", systemImage: "arrow.clockwise")
                }

                Button {
                    engine.openAntigravityWebSettings()
                } label: {
                    Label("Cài Đặt Web Antigravity", systemImage: "slider.horizontal.3")
                }

                Button {
                    engine.setRemoteUiEnabled(false)
                } label: {
                    Label("Chuyển Sang Giao Diện Web Gốc", systemImage: "globe")
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
            }
            .accessibilityLabel("Bộ lọc và tùy chọn")

            Button {
                engine.selectedTab = .settings
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Cài Đặt")
        }
    }

    // MARK: - Conversation Toolbar (Single-Tier Liquid Glass Bar Inside Chat)
    @ToolbarContentBuilder
    private var remoteConversationToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                engine.returnToRemoteHome()
            } label: {
                Image(systemName: "chevron.backward")
            }
            .accessibilityLabel("Quay lại danh sách")
        }

        ToolbarItem(placement: .principal) {
            let title = engine.activeConversationTitle.isEmpty
                ? (engine.remoteFeed?.activeChatTitle ?? engine.activeWorkspace?.name ?? "Hội Thoại")
                : engine.activeConversationTitle
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                engine.toggleChatPanel()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .accessibilityLabel("Mở bảng công cụ")

            workspaceOptionsMenu
        }
    }

    // MARK: - Classic Web Toolbar (Fallback / Web Gốc Mode)
    @ToolbarContentBuilder
    private var classicWebToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Menu {
                if engine.backHistoryItems.isEmpty {
                    Text("Chưa có lịch sử trang trước")
                } else {
                    Section("Lịch Sử Trang Trước") {
                        ForEach(Array(engine.backHistoryItems.enumerated()), id: \.offset) { _, item in
                            Button {
                                engine.goToHistoryItem(item)
                            } label: {
                                let itemTitle = (item.title?.isEmpty == false) ? item.title! : item.url.absoluteString
                                Text(itemTitle)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.backward")
            } primaryAction: {
                engine.goBack()
            }
            .disabled(!engine.canGoBack)
            .accessibilityLabel("Quay lại")

            Button {
                engine.goHome()
            } label: {
                Image(systemName: "house")
            }
            .accessibilityLabel("Trang chủ")

            Button {
                engine.reloadActiveTab()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("Tải lại")
        }

        ToolbarItem(placement: .topBarTrailing) {
            workspaceOptionsMenu
        }

        ToolbarItem(placement: .confirmationAction) {
            Button {
                engine.toggleFullscreen()
            } label: {
                Label("Mở rộng", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .accessibilityLabel("Chế độ toàn màn hình")
        }
    }

    private var workspaceOptionsMenu: some View {
        Menu {
            if engine.remoteUiEnabled && engine.isViewingConversation {
                Section("Hội Thoại") {
                    Button {
                        engine.openChatWebMenu()
                    } label: {
                        Label("Menu Hội Thoại Web", systemImage: "ellipsis.circle")
                    }

                    Button {
                        engine.reloadActiveTab()
                    } label: {
                        Label("Tải Lại Hội Thoại", systemImage: "arrow.clockwise")
                    }

                    Button {
                        engine.toggleFullscreen()
                    } label: {
                        Label("Chế Độ Toàn Màn Hình", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
            }

            Section("Chế Độ Giao Diện") {
                Button {
                    engine.setRemoteUiEnabled(!engine.remoteUiEnabled)
                } label: {
                    if engine.remoteUiEnabled {
                        Label("Chuyển Về Giao Diện Web Gốc", systemImage: "globe")
                    } else {
                        Label("Bật Giao Diện Remote Native", systemImage: "rectangle.on.rectangle.angled")
                    }
                }
            }

            Section("Chuyển Dự Án Nhanh") {
                ForEach(engine.workspaces) { ws in
                    Button {
                        engine.switchWorkspace(to: ws.id, jumpToWorkspaceTab: true)
                    } label: {
                        if ws.id == engine.activeWorkspaceId {
                            Label(ws.name, systemImage: "checkmark")
                        } else {
                            Label(ws.name, systemImage: "folder")
                        }
                    }
                }
            }

            Section("Tiện Ích") {
                Button {
                    engine.isPresentingQRScanner = true
                } label: {
                    Label("Quét Mã QR Dự Án", systemImage: "qrcode.viewfinder")
                }

                Button {
                    engine.navigateToGoogleLogin()
                } label: {
                    Label("Chuyển Tài Khoản Google", systemImage: "person.crop.circle")
                }

                Button {
                    engine.selectedTab = .usage
                } label: {
                    Label("Hạn Mức Tài Khoản", systemImage: "speedometer")
                }

                Button {
                    engine.openDownloadsTab()
                } label: {
                    Label("Trình Quản Lý Tải Về", systemImage: "arrow.down.circle")
                }
            }

            Section("Tỷ Lệ Hiển Thị (\(Int(engine.currentZoom * 100))%)") {
                Button {
                    engine.adjustZoom(by: 0.1)
                } label: {
                    Label("Phóng To (+10%)", systemImage: "plus.magnifyingglass")
                }

                Button {
                    engine.adjustZoom(by: -0.1)
                } label: {
                    Label("Thu Nhỏ (-10%)", systemImage: "minus.magnifyingglass")
                }

                Button {
                    engine.setZoom(1.0)
                } label: {
                    Label("Đặt Lại 100%", systemImage: "arrow.counterclockwise")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Tùy chọn thêm")
    }
}

// MARK: - Native Remote Workspace Home Feed (Keeps 5-Tab Bar)
private struct RemoteWorkspaceHomeView: View {
    @ObservedObject var engine: WorkspaceEngine
    @Binding var searchText: String
    @Binding var isSearching: Bool
    @Binding var selectedFilter: RemoteFeedFilter

    @State private var collapsedSectionIds: Set<String> = []

    private var filteredSections: [RemoteConversationSection] {
        guard let sections = engine.remoteFeed?.sections else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return sections.compactMap { section in
            switch selectedFilter {
            case .all:
                break
            case .pinned:
                if section.kind != "pinned" { return nil }
            case .projects:
                if section.kind != "project" { return nil }
            case .conversations:
                if section.kind != "conversations" { return nil }
            }

            if query.isEmpty {
                return section
            }
            if section.title.lowercased().contains(query) {
                return section
            }
            let matched = section.items.filter {
                $0.title.lowercased().contains(query) ||
                ($0.subtitle?.lowercased().contains(query) == true)
            }
            guard !matched.isEmpty else { return nil }
            var copy = section
            copy.items = matched
            return copy
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Subtle top emblem + divider like native Antigravity Remote
                    VStack(spacing: 10) {
                        AntigravityArchShape()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 24, height: 24)
                        Divider()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)

                    if isSearching {
                        searchBarRow
                    }

                    if filteredSections.isEmpty {
                        emptyOrLoadingView
                    } else {
                        ForEach(filteredSections) { section in
                            sectionBlock(section)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 88)
            }
            .refreshable {
                engine.refreshRemoteFeed(clickWebRefresh: true)
                try? await Task.sleep(nanoseconds: 900_000_000)
            }

            floatingBottomActions
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }

    private var searchBarRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Tìm hội thoại hoặc dự án...", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Button("Đóng") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    searchText = ""
                    isSearching = false
                }
            }
            .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .flatScrollCard(cornerRadius: 14)
    }

    private func sectionBlock(_ section: RemoteConversationSection) -> some View {
        let isCollapsed = collapsedSectionIds.contains(section.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isCollapsed {
                            collapsedSectionIds.remove(section.id)
                        } else {
                            collapsedSectionIds.insert(section.id)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: sectionSymbol(for: section))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(section.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if section.hasNewButton {
                    Button {
                        engine.startNewRemoteConversation(inProject: section.title)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tạo hội thoại mới trong \(section.title)")
                }
            }

            if !isCollapsed {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(section.items) { item in
                        conversationRow(item)
                    }
                }
                .padding(.leading, 22)
            }
        }
    }

    private func conversationRow(_ item: RemoteConversationItem) -> some View {
        Button {
            engine.openRemoteConversation(item)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let sub = item.subtitle, !sub.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.caption2)
                            Text(sub)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if item.isBusy {
                    ProgressView()
                        .controlSize(.mini)
                }

                if !item.timeText.isEmpty {
                    Text(item.timeText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyOrLoadingView: some View {
        VStack(spacing: 14) {
            if engine.remoteFeed == nil || engine.isRefreshingRemoteFeed {
                ProgressView()
                    .controlSize(.regular)
                Text("Đang đồng bộ danh sách từ \(engine.remoteHostDisplayName)...")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                Text("Nếu phiên web đang yêu cầu đăng nhập hoặc xác nhận, bạn có thể mở giao diện web gốc để thao tác trực tiếp.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "tray")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Không tìm thấy hội thoại phù hợp")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            HStack(spacing: 10) {
                Button {
                    engine.refreshRemoteFeed(clickWebRefresh: true)
                } label: {
                    Label("Làm Mới", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .liquidGlassButton(prominent: true, tint: .blue)

                Button {
                    engine.setRemoteUiEnabled(false)
                } label: {
                    Label("Mở Web Gốc", systemImage: "globe")
                        .font(.subheadline.weight(.semibold))
                }
                .liquidGlassButton()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .flatScrollCard(cornerRadius: 18)
        .padding(.top, 20)
    }

    private var floatingBottomActions: some View {
        LiquidGlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    engine.startNewRemoteConversation()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.bold))
                        Text("Mới trên \(engine.remoteHostDisplayName)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        isSearching.toggle()
                        if !isSearching {
                            searchText = ""
                        }
                    }
                } label: {
                    Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 46)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tìm kiếm hội thoại")
            }
        }
    }

    private func sectionSymbol(for section: RemoteConversationSection) -> String {
        switch section.kind {
        case "pinned": return "pin"
        case "project": return "folder"
        default: return "bubble.left.and.bubble.right"
        }
    }
}
