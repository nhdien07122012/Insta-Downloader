import SwiftUI

struct AlbumsView: View {
    @EnvironmentObject private var store: AppStore

    private let albumColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    SmartCategoryCard(
                        title: "Yêu thích",
                        subtitle: "\(store.favorites.count) ảnh",
                        symbol: "heart.fill",
                        tint: .red
                    ) {
                        store.activeFilter = .favorites
                        store.selectedTab = .library
                    }

                    SmartCategoryCard(
                        title: "Video",
                        subtitle: "\(store.photos.filter(\.isVideo).count) video",
                        symbol: "video.fill",
                        tint: .blue
                    ) {
                        store.activeFilter = .video
                        store.selectedTab = .library
                    }

                    SmartCategoryCard(
                        title: "Carousels",
                        subtitle: "\(store.postAlbums.filter { $0.photos.count > 1 }.count) bài",
                        symbol: "square.stack.3d.up.fill",
                        tint: .purple
                    ) {
                        store.activeFilter = .album
                        store.selectedTab = .library
                    }
                }
                .padding(.horizontal, 16)

                HStack {
                    Text("Album theo bài viết (\(store.postAlbums.count))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)

                if store.postAlbums.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Chưa có Album nào")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else {
                    LazyVGrid(columns: albumColumns, spacing: 12) {
                        ForEach(store.postAlbums) { album in
                            NavigationLink(value: album) {
                                AlbumGridCard(album: album)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .navigationTitle("Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await store.refreshPhotos(isBackground: false) }
                    } label: {
                        Label("Làm mới Album", systemImage: "arrow.clockwise")
                    }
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
        .navigationDestination(for: PostAlbum.self) { album in
            AlbumDetailView(album: album)
        }
    }
}

private struct SmartCategoryCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .darkFlatCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}

private struct AlbumGridCard: View {
    let album: PostAlbum
    @State private var coverImage: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(white: 0.14)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.25))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 3) {
                        Image(systemName: "square.on.square")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.blue)
                        Text("\(album.photos.count)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .padding(8)
                }
                .clipped()

            VStack(alignment: .leading, spacing: 2) {
                Text(album.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(album.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .darkFlatCard(cornerRadius: 16)
        .task(id: album.coverPhoto.messageId) {
            coverImage = await MediaCacheManager.shared.loadThumbnail(for: album.coverPhoto)
        }
    }
}

struct AlbumDetailView: View {
    @EnvironmentObject private var store: AppStore
    let album: PostAlbum

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(album.title)
                        .font(.title3.bold())
                        .foregroundStyle(.white)

                    Label(
                        album.date.formatted(date: .long, time: .omitted),
                        systemImage: "calendar"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let orig = album.originalUrl, let url = URL(string: orig) {
                        Link(destination: url) {
                            Label(
                                "Xem bài viết gốc trên \(album.coverPhoto.platformDisplayName)",
                                systemImage: "arrow.up.right.square"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.pink)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .darkFlatCard(cornerRadius: 16)
                .padding(.horizontal, 16)

                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(album.photos) { photo in
                        PhotoThumbnailCell(
                            photo: photo,
                            isSelectionMode: false,
                            isSelected: false,
                            onTap: {
                                store.viewerContext = ViewerContext(
                                    photos: album.photos,
                                    initialPhotoId: photo.id
                                )
                            },
                            onLongPress: {}
                        )
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .navigationTitle("\(album.photos.count) ảnh")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !album.photos.filter({ !$0.isVideo }).isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.startRandomSlideshow(from: album.photos, title: album.title)
                    } label: {
                        Label("Trình chiếu", systemImage: "play.fill")
                    }
                }
            }
        }
    }
}
