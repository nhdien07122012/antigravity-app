import SwiftUI

struct ProjectsTabView: View {
    @ObservedObject var engine: WorkspaceEngine

    @State private var renamingWorkspace: RemoteWorkspace? = nil
    @State private var renameInput: String = ""
    @State private var updatingUrlWorkspace: RemoteWorkspace? = nil
    @State private var urlInput: String = ""
    @State private var showPasteNewProjectAlert: Bool = false
    @State private var pasteNewProjectUrl: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    quickConnectCard
                    projectsListSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Dự Án")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        pasteNewProjectUrl = clip.hasPrefix("http") ? clip : ""
                        showPasteNewProjectAlert = true
                    } label: {
                        Image(systemName: "link.badge.plus")
                    }
                    .accessibilityLabel("Dán liên kết dự án mới")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        engine.reloadActiveTab()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Tải lại dự án hiện tại")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        engine.isPresentingQRScanner = true
                    } label: {
                        Text("Quét QR")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .alert("Đổi Tên Dự Án", isPresented: Binding(
                get: { renamingWorkspace != nil },
                set: { if !$0 { renamingWorkspace = nil } }
            )) {
                TextField("Tên dự án", text: $renameInput)
                Button("Lưu") {
                    if let ws = renamingWorkspace {
                        engine.renameWorkspace(ws, newName: renameInput)
                    }
                    renamingWorkspace = nil
                }
                Button("Hủy", role: .cancel) { renamingWorkspace = nil }
            } message: {
                Text("Nhập tên gợi nhớ cho không gian làm việc này:")
            }
            .alert("Cập Nhật Liên Kết Dự Án", isPresented: Binding(
                get: { updatingUrlWorkspace != nil },
                set: { if !$0 { updatingUrlWorkspace = nil } }
            )) {
                TextField("https://antigravity.google.com/...", text: $urlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Cập Nhật & Tải Lại") {
                    if let ws = updatingUrlWorkspace {
                        engine.updateWorkspaceUrl(ws, newUrl: urlInput)
                    }
                    updatingUrlWorkspace = nil
                }
                Button("Hủy", role: .cancel) { updatingUrlWorkspace = nil }
            } message: {
                Text("Nhập hoặc dán liên kết Google Antigravity Remote mới:")
            }
            .alert("Thêm Dự Án Từ Liên Kết", isPresented: $showPasteNewProjectAlert) {
                TextField("https://antigravity.google.com/...", text: $pasteNewProjectUrl)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Mở Dự Án") {
                    let clean = pasteNewProjectUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        engine.handleScannedWorkspace(url: clean, customName: nil)
                    }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Dán URL phiên Antigravity Remote để mở thành không gian độc lập:")
            }
        }
    }

    private var quickConnectCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 40, height: 40)
                    .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kết Nối Không Gian Mới")
                        .font(.subheadline.weight(.semibold))
                    Text("Quét mã QR hoặc dán liên kết để chạy song song nhiều dự án.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Button {
                    engine.isPresentingQRScanner = true
                } label: {
                    Label("Quét Mã QR", systemImage: "qrcode")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    pasteNewProjectUrl = clip.hasPrefix("http") ? clip : ""
                    showPasteNewProjectAlert = true
                } label: {
                    Label("Dán Link", systemImage: "doc.on.clipboard")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .flatScrollCard(cornerRadius: 16, tint: .blue)
    }

    private var projectsListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DANH SÁCH KHÔNG GIAN (\(engine.workspaces.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 4)

            ForEach(engine.workspaces) { ws in
                workspaceCard(ws)
            }
        }
    }

    private func workspaceCard(_ ws: RemoteWorkspace) -> some View {
        let isActive = (ws.id == engine.activeWorkspaceId)
        let initial = String(ws.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()

        return HStack(spacing: 12) {
            Button {
                engine.switchWorkspace(to: ws.id, jumpToWorkspaceTab: true)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isActive ? Color.blue : Color.primary.opacity(0.1))
                            .frame(width: 44, height: 44)
                        Text(initial.isEmpty ? "A" : initial)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(isActive ? .white : .primary)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(ws.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if isActive {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.blue)
                            }
                        }

                        Text(ws.url)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if let email = ws.accountEmail, !email.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.caption2)
                                Text(email)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.blue)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    engine.switchWorkspace(to: ws.id, jumpToWorkspaceTab: true)
                } label: {
                    Label("Mở Không Gian Này", systemImage: "arrow.up.right.square")
                }

                Button {
                    engine.reloadWorkspace(ws)
                } label: {
                    Label("Tải Lại Trang", systemImage: "arrow.clockwise")
                }

                Button {
                    renameInput = ws.name
                    renamingWorkspace = ws
                } label: {
                    Label("Đổi Tên Dự Án", systemImage: "pencil")
                }

                Button {
                    urlInput = ws.url
                    updatingUrlWorkspace = ws
                } label: {
                    Label("Cập Nhật Liên Kết", systemImage: "link")
                }

                if engine.workspaces.count > 1 {
                    Divider()
                    Button(role: .destructive) {
                        engine.removeWorkspace(ws)
                    } label: {
                        Label("Đóng Tab Dự Án", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
            }
        }
        .padding(14)
        .flatScrollCard(cornerRadius: 16, tint: isActive ? .blue : nil)
    }
}
