import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if !store.config.isLoggedIn {
                        Button {
                            store.selectedTab = .settings
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.badge.key.fill")
                                    .font(.title3)
                                    .foregroundStyle(.blue)
                                    .frame(width: 40, height: 40)
                                    .background(Color.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Chưa đăng nhập Telegram")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text("Chạm để nhập SĐT & nhận mã OTP kết nối kênh")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .darkFlatCard(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                    }

                    if let error = store.errorMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Thử lại") {
                                Task { await store.refreshPhotos(isBackground: false) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                        }
                        .padding(12)
                        .darkFlatCard(cornerRadius: 14)
                        .padding(.horizontal, 16)
                    }

                    if !store.isSelectionMode {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LibraryFilter.allCases) { filter in
                                    let isSelected = store.activeFilter == filter
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            store.activeFilter = filter
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: filter.symbolName)
                                                .font(.caption2.weight(.semibold))
                                            Text(filter.rawValue)
                                                .font(.caption.weight(.semibold))
                                                .lineLimit(1)
                                                .fixedSize()
                                        }
                                        .foregroundStyle(isSelected ? .white : .secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule()
                                                .fill(isSelected ? Color.blue.opacity(0.85) : Color(white: 0.14))
                                                .overlay {
                                                    Capsule().strokeBorder(
                                                        Color.white.opacity(isSelected ? 0.25 : 0.08),
                                                        lineWidth: 0.8
                                                    )
                                                }
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    if store.isLoading && store.photos.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(.white)
                            Text("Đang tải ảnh từ Telegram...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 40)
                    }

                    PhotoGridView(
                        groups: store.groupedPhotos,
                        allFlatPhotos: store.filteredPhotos,
                        emptyTitle: store.activeFilter == .favorites
                            ? "Chưa có ảnh yêu thích"
                            : "Chưa có ảnh hoặc video nào",
                        emptySubtitle: store.activeFilter == .favorites
                            ? "Mở bất kỳ bức ảnh nào và chạm biểu tượng trái tim để lưu vào đây."
                            : "Kéo xuống để tải ảnh mới từ Telegram hoặc bấm Thêm để nhập liên kết.",
                        emptySymbol: store.activeFilter == .favorites ? "heart" : "photo.on.rectangle.angled"
                    )

                    if !store.photos.isEmpty && (store.hasMoreHistory || store.isLoadingOlder) {
                        Group {
                            if store.isLoadingOlder {
                                HStack(spacing: 10) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                    Text("Đang tải thêm ảnh cũ hơn (\(store.photos.count) ảnh)...")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            } else {
                                Button {
                                    Task { await store.loadMoreOlderPhotos() }
                                } label: {
                                    Label("Tải thêm ảnh cũ hơn", systemImage: "arrow.down.circle")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.blue)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    Task { await store.loadMoreOlderPhotos() }
                                }
                            }
                        }
                        .darkFlatCard(cornerRadius: 14)
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, store.isSelectionMode ? 96 : 24)
            }
            .refreshable {
                await store.refreshPhotos(isBackground: false)
            }

            if store.isSelectionMode {
                floatingSelectionBar
            }
        }
        .background(Color.black)
        .navigationTitle(
            store.isSelectionMode
                ? (store.selectedPhotoIds.isEmpty ? "Chọn mục" : "Đã chọn \(store.selectedPhotoIds.count)")
                : "Thư viện"
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { libraryToolbar }
        .toolbar(store.isSelectionMode ? .hidden : .visible, for: .tabBar)
    }

    @ViewBuilder
    private var floatingSelectionBar: some View {
        LiquidGlassGroup(spacing: 12) {
            HStack(spacing: 16) {
                ShareLink(
                    item: shareItemsPreviewText,
                    subject: Text("InstaPhotos"),
                    message: Text("Chia sẻ từ InstaPhotos")
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 38)
                }
                .disabled(store.selectedPhotoIds.isEmpty)

                Spacer()

                Text(
                    store.selectedPhotoIds.isEmpty
                        ? "Chạm vào ảnh để chọn"
                        : "Đã chọn \(store.selectedPhotoIds.count) ảnh"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()

                Spacer()

                Button(role: .destructive) {
                    store.isBatchDeleteAlertOpen = true
                } label: {
                    Image(systemName: "trash")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(store.selectedPhotoIds.isEmpty ? .gray : .red)
                        .frame(width: 38, height: 38)
                }
                .disabled(store.selectedPhotoIds.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .liquidGlassCapsule(interactive: true)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var shareItemsPreviewText: String {
        let urls = store.photos
            .filter { store.selectedPhotoIds.contains($0.id) }
            .compactMap { $0.originalUrl ?? $0.remoteUrl }
        return urls.isEmpty ? "InstaPhotos (\(store.selectedPhotoIds.count) mục)" : urls.joined(separator: "\n")
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        if store.isSelectionMode {
            ToolbarItem(placement: .topBarLeading) {
                Button("Hủy") {
                    store.exitSelectionMode()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(store.allFilteredSelected ? "Bỏ chọn" : "Chọn tất cả") {
                    store.toggleSelectAll()
                }
            }
        } else {
            ToolbarItemGroup(placement: .topBarLeading) {
                if !store.filteredPhotos.isEmpty {
                    Button {
                        store.enterSelectionMode()
                    } label: {
                        Label("Chọn", systemImage: "checkmark.circle")
                    }
                }

                Button {
                    Task { await store.refreshPhotos(isBackground: false) }
                } label: {
                    Label("Làm mới", systemImage: "arrow.clockwise")
                }
                .disabled(store.isLoading)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Menu {
                        ForEach(LibraryFilter.allCases) { filter in
                            Button {
                                store.activeFilter = filter
                            } label: {
                                Label(
                                    filter.rawValue,
                                    systemImage: store.activeFilter == filter ? "checkmark" : filter.symbolName
                                )
                            }
                        }
                    } label: {
                        Label("Bộ lọc hiển thị", systemImage: "line.3.horizontal.decrease.circle")
                    }

                    if !store.filteredPhotos.isEmpty {
                        Button {
                            store.startRandomSlideshow(
                                from: store.activeFilter == .all ? store.photos : store.filteredPhotos,
                                title: store.activeFilter == .all ? "Trình chiếu ngẫu nhiên" : "Trình chiếu: \(store.activeFilter.rawValue)"
                            )
                        } label: {
                            Label("Trình chiếu ngẫu nhiên", systemImage: "shuffle")
                        }

                        Button {
                            store.enterSelectionMode()
                        } label: {
                            Label("Chọn nhiều ảnh", systemImage: "checkmark.circle")
                        }
                    }

                    if store.config.isLoggedIn {
                        Button {
                            Task { await store.triggerScan(limit: 20) }
                        } label: {
                            Label("Quét 20 tin trên Kênh", systemImage: "antenna.radiowaves.left.and.right")
                        }

                        Button {
                            store.startBackgroundHistorySync(forceRestart: true)
                        } label: {
                            Label("Tải toàn bộ lịch sử kênh", systemImage: "clock.arrow.circlepath")
                        }
                    }

                    Divider()

                    Button {
                        store.isVersionAlertOpen = true
                    } label: {
                        Label("Thông tin phiên bản", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Thêm") {
                    store.openAddSheet()
                }
            }
        }
    }
}
