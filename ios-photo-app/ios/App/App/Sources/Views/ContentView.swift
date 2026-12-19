import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $store.selectedTab) {
                ForEach(AppTab.allCases) { tab in
                    Tab(tab.title, systemImage: tab.symbolName, value: tab) {
                        Group {
                            if tab == .albums {
                                NavigationStack(path: $store.albumNavPath) {
                                    AlbumsView()
                                }
                            } else {
                                NavigationStack {
                                    tabContent(for: tab)
                                }
                            }
                        }
                    }
                }
            }
            .tint(.pink)

            VStack(spacing: 8) {
                if let toast = store.toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: store.toastSymbol)
                            .foregroundStyle(.white)
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule()
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let clipURL = store.clipboardPromptURL {
                    HStack(spacing: 12) {
                        Image(systemName: "link.badge.plus")
                            .font(.title3)
                            .foregroundStyle(.pink)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phát hiện liên kết mới")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(clipURL)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button("Bỏ qua") {
                            store.dismissClipboardPrompt(andDownload: false)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                        Button("Tải ngay") {
                            store.dismissClipboardPrompt(andDownload: true)
                        }
                        .font(.caption.weight(.semibold))
                        .liquidGlassButton(prominent: true, tint: .pink)
                    }
                    .padding(12)
                    .liquidGlassSurface(cornerRadius: 18, interactive: true)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.top, 8)
            .zIndex(50)
        }
        .sheet(isPresented: $store.isAddSheetOpen) {
            AddPhotoSheet()
                .environmentObject(store)
        }
        .fullScreenCover(item: $store.viewerContext) { context in
            PhotoViewerView(context: context)
                .environmentObject(store)
        }
        .fullScreenCover(item: $store.slideshowContext) { context in
            SlideshowView(context: context)
                .environmentObject(store)
        }
        .confirmationDialog(
            "Xóa \(store.selectedPhotoIds.count) ảnh đã chọn?",
            isPresented: $store.isBatchDeleteAlertOpen,
            titleVisibility: .visible
        ) {
            Button("Xóa \(store.selectedPhotoIds.count) ảnh", role: .destructive) {
                Task { await store.deleteSelectedPhotos() }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Các ảnh này sẽ bị xóa vĩnh viễn khỏi Kênh Telegram và bộ nhớ thiết bị. Thao tác này không thể hoàn tác.")
        }
        .alert("InstaPhotos", isPresented: $store.isVersionAlertOpen) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Phiên bản 2.1.0 (Build 29)\nGiao diện Native SwiftUI Liquid Glass iOS 26+")
        }
    }

    @ViewBuilder
    private func tabContent(for tab: AppTab) -> some View {
        switch tab {
        case .library:
            LibraryView()
        case .memories:
            MemoriesView()
        case .albums:
            AlbumsView()
        case .search:
            SearchView()
        case .settings:
            SettingsView()
        }
    }
}
