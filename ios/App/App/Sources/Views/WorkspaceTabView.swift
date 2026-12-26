import SwiftUI
import WebKit

struct WorkspaceTabView: View {
    @ObservedObject var engine: WorkspaceEngine

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                KeepAliveWebContainerView(controller: engine.containerViewController)
                    .ignoresSafeArea(.container, edges: engine.isFullscreen ? [.bottom] : [])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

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
            .navigationTitle(engine.activeWorkspace?.name ?? "Không Gian")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(engine.isFullscreen ? .hidden : .visible, for: .navigationBar)
            .toolbar(engine.isFullscreen ? .hidden : .visible, for: .tabBar)
            .toolbar {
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
                    Menu {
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

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        engine.toggleFullscreen()
                    } label: {
                        Label("Mở rộng", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .accessibilityLabel("Chế độ toàn màn hình")
                }
            }
        }
    }
}
