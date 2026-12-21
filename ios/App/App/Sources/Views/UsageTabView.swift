import SwiftUI

struct UsageTabView: View {
    @ObservedObject var engine: WorkspaceEngine
    @ObservedObject var usageService = UsageQuotaService.shared

    @State private var showInteractiveWebSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    accountHeaderCard
                    if usageService.currentSnapshot != nil {
                        quotaGroupsSection
                        syncBannerIfNeeded
                    } else {
                        syncBannerIfNeeded
                        quotaGroupsSection
                    }
                    fallbackActionsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable {
                await usageService.refreshUsageAsync(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl)
            }
            .navigationTitle("Hạn Mức")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                usageService.onUsageTabSelected(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, trigger: .viewAppear)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showInteractiveWebSheet = true
                    } label: {
                        Image(systemName: "globe")
                    }
                    .accessibilityLabel("Mở trang hạn mức gốc trên web")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            usageService.refreshUsage(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, forceReload: false)
                        } label: {
                            Label("Đồng Bộ Nhanh Hạn Mức", systemImage: "bolt.horizontal.circle")
                        }

                        Button {
                            usageService.refreshUsage(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, forceReload: true)
                        } label: {
                            Label("Tải Lại Đầy Đủ Từ Web", systemImage: "arrow.triangle.2.circlepath")
                        }

                        Button {
                            showInteractiveWebSheet = true
                        } label: {
                            Label("Mở Bảng Usage Trực Tiếp", systemImage: "rectangle.portrait.and.arrow.right")
                        }

                        Divider()

                        Button {
                            engine.navigateToGoogleLogin()
                        } label: {
                            Label("Chuyển Tài Khoản Google", systemImage: "person.crop.circle")
                        }

                        Button {
                            engine.isPresentingQRScanner = true
                        } label: {
                            Label("Quét Mã QR Dự Án", systemImage: "qrcode.viewfinder")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Tùy chọn hạn mức")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        usageService.refreshUsage(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, forceReload: false)
                    } label: {
                        Text("Làm Mới")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .disabled(usageService.syncState.isLoading)
                }
            }
            .sheet(isPresented: $showInteractiveWebSheet) {
                InteractiveUsageSheetView(
                    targetUrl: usageService.effectiveProbeUrl(for: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl),
                    workspace: engine.activeWorkspace,
                    autoCloseOnCapture: true,
                    onCaptured: {
                        showInteractiveWebSheet = false
                    }
                )
            }
        }
    }

    // MARK: - Account & Plan Card
    private var accountHeaderCard: some View {
        let snap = usageService.currentSnapshot
        let resolvedAccount: String = {
            if let snapEmail = snap?.accountEmail, !snapEmail.isEmpty {
                if let idx = snap?.sessionIndex, !idx.isEmpty, idx != "0" {
                    return "\(snapEmail) (/u/\(idx)/)"
                }
                return snapEmail
            }
            return engine.activeAccountDisplay
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 42, height: 42)
                    .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(resolvedAccount)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if usageService.syncState.isLoading {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Đang đồng bộ hạn mức...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if let fetchedAt = snap?.fetchedAt {
                            Image(systemName: "clock")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("Cập nhật \(fetchedAt.relativeDisplay)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Chưa có dữ liệu hạn mức đã lưu")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 4)
            }

            if let planName = snap?.planName, !planName.isEmpty {
                Divider()

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(planName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let subtitle = snap?.planSubtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if let upgrade = snap?.upgradeLabel, !upgrade.isEmpty {
                        Button {
                            showInteractiveWebSheet = true
                        } label: {
                            Text(upgrade)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .flatScrollCard(cornerRadius: 16, tint: .blue)
    }

    // MARK: - Loading / Error / Login Prompt Banner
    @ViewBuilder
    private var syncBannerIfNeeded: some View {
        switch usageService.syncState {
        case .loading(let statusText):
            if usageService.currentSnapshot == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text(statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                    Text("Hệ thống đang chạy đồng bộ trực tiếp trên web ở chế độ ẩn để cập nhật hạn mức mới nhất.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .flatScrollCard(cornerRadius: 16)
            }

        case .loginRequired(let message):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    Text("Cần Đăng Nhập Tài Khoản Google")
                        .font(.subheadline.weight(.semibold))
                }
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button {
                        engine.navigateToGoogleLogin()
                    } label: {
                        Label("Đăng Nhập Google", systemImage: "person.crop.circle")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.blue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showInteractiveWebSheet = true
                    } label: {
                        Label("Mở Bảng Gốc", systemImage: "globe")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .flatScrollCard(cornerRadius: 16, tint: .orange)

        case .error(let message):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    Text("Chưa Đồng Bộ Được Tự Động")
                        .font(.subheadline.weight(.semibold))
                }
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button {
                        usageService.refreshUsage(workspace: engine.activeWorkspace, liveUrl: engine.activeLiveWebUrl, forceReload: false)
                    } label: {
                        Label("Thử Lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.blue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showInteractiveWebSheet = true
                    } label: {
                        Label("Mở Web Gốc", systemImage: "globe")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }

                if let diag = usageService.lastDiagnostics, !diag.isEmpty {
                    DisclosureGroup("Chi tiết chẩn đoán") {
                        Text(diag)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .flatScrollCard(cornerRadius: 16, tint: .orange)

        case .idle, .loaded:
            EmptyView()
        }
    }

    // MARK: - Model Quota Groups
    @ViewBuilder
    private var quotaGroupsSection: some View {
        if let snapshot = usageService.currentSnapshot {
            ForEach(snapshot.groups) { group in
                modelGroupCard(group)
            }
        }
    }

    private func modelGroupCard(_ group: UsageModelGroup) -> some View {
        let symbol = groupSymbolName(for: group.name)
        let tint = groupTintColor(for: group.name)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(group.name)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()
            }

            VStack(spacing: 12) {
                ForEach(Array(group.metrics.enumerated()), id: \.element.id) { index, metric in
                    if index > 0 {
                        Divider()
                    }
                    metricRow(metric)
                }
            }
        }
        .padding(14)
        .flatScrollCard(cornerRadius: 16)
    }

    private func metricRow(_ metric: UsageLimitMetric) -> some View {
        let color = quotaStatusColor(percentLeft: metric.percentLeft)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(metric.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                if let reset = metric.resetText, !reset.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.caption2)
                        Text(reset)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Text("Còn \(metric.percentLeft)%")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(metric.percentLeft == 0 ? .orange : .primary)

                RingGaugeView(progress: Double(metric.percentLeft) / 100.0, tint: color)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Helpful Quick Footer
    private var fallbackActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CÔNG CỤ ĐỒNG BỘ")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                Button {
                    showInteractiveWebSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.blue)
                            .frame(width: 34, height: 34)
                            .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Xem & Đồng Bộ Trực Tiếp Trên Web")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("Mở nhanh màn hình hạn mức gốc trên web của Google Antigravity")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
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

                Divider().padding(.leading, 56)

                Button {
                    engine.navigateToGoogleLogin()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.2.badge.gearshape.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 34, height: 34)
                            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Đổi Tài Khoản Google Kiểm Tra Hạn Mức")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("Hạn mức được lưu riêng theo từng Gmail đang đăng nhập")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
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
            .flatScrollCard(cornerRadius: 16)
        }
    }

    // MARK: - Visual Helpers
    private func groupSymbolName(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("gemini") { return "sparkles" }
        if lower.contains("claude") || lower.contains("gpt") { return "cpu" }
        return "square.stack.3d.up"
    }

    private func groupTintColor(for name: String) -> Color {
        let lower = name.lowercased()
        if lower.contains("gemini") { return .blue }
        if lower.contains("claude") || lower.contains("gpt") { return .purple }
        return .teal
    }

    private func quotaStatusColor(percentLeft: Int) -> Color {
        if percentLeft >= 50 { return .green }
        if percentLeft >= 20 { return .green }
        return .orange
    }
}

// MARK: - Circular Ring Progress Gauge (Apple Health / Antigravity Usage Style)
private struct RingGaugeView: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.14), lineWidth: 3.5)

            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, progress))))
                .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.45, dampingFraction: 0.8), value: progress)
        }
        .frame(width: 24, height: 24)
    }
}
