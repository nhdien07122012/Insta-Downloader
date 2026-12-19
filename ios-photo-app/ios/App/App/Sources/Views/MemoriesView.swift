import SwiftUI

struct MemoriesView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dành Cho Bạn")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Text("Các khoảnh khắc và bộ sưu tập nổi bật")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)

                let slideshowPhotoCount = store.photos.filter { !$0.isVideo }.count
                if slideshowPhotoCount > 0 {
                    HStack(spacing: 12) {
                        Image(systemName: "play.rectangle.on.rectangle.fill")
                            .font(.title3)
                            .foregroundStyle(.pink)
                            .frame(width: 42, height: 42)
                            .background(Color.pink.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Trình chiếu ngẫu nhiên")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Phát ngẫu nhiên \(slideshowPhotoCount) ảnh từ Kênh")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            store.startRandomSlideshow()
                        } label: {
                            Label("Phát", systemImage: "play.fill")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .liquidGlassButton(prominent: true, tint: .pink)
                    }
                    .padding(14)
                    .darkFlatCard(cornerRadius: 18)
                    .padding(.horizontal, 16)
                }

                if let hero = store.photos.first {
                    Button {
                        store.viewerContext = ViewerContext(photos: store.photos, initialPhotoId: hero.id)
                    } label: {
                        MemoriesHeroCard(photo: hero)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.largeTitle)
                            .foregroundStyle(.purple)
                        Text("Chưa có kỷ niệm nào")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Hãy tải thêm ảnh từ Instagram hoặc X để xem gợi ý khoảnh khắc tại đây.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                    .darkFlatCard(cornerRadius: 20)
                    .padding(.horizontal, 16)
                }

                if !store.featuredCreators.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Tác giả lưu trữ nhiều nhất", systemImage: "person.2.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(store.featuredCreators) { creator in
                                    Button {
                                        store.searchQuery = creator.author
                                        store.selectedTab = .search
                                    } label: {
                                        VStack(spacing: 6) {
                                            CreatorAvatarView(photo: creator.coverPhoto)
                                            Text("@\(creator.author)")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text("\(creator.count) ảnh")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(width: 78)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                let multiAlbums = store.postAlbums.filter { $0.photos.count > 1 }
                if !multiAlbums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Bài viết nhiều ảnh đáng nhớ", systemImage: "square.stack.3d.up.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)

                        LazyVStack(spacing: 10) {
                            ForEach(Array(multiAlbums.prefix(5))) { album in
                                Button {
                                    store.selectedTab = .albums
                                    store.albumNavPath = NavigationPath()
                                    store.albumNavPath.append(album)
                                } label: {
                                    HStack(spacing: 12) {
                                        AlbumThumbSquare(photo: album.coverPhoto, size: 62)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(album.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(album.coverPhoto.caption ?? "Bài viết đã lưu")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Text("Bộ sưu tập \(album.photos.count) ảnh")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.purple)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Color.purple.opacity(0.18), in: Capsule())
                                        }

                                        Spacer()

                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(12)
                                    .darkFlatCard(cornerRadius: 16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .navigationTitle("Kỷ niệm")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    store.startRandomSlideshow()
                } label: {
                    Label("Trình chiếu", systemImage: "play.rectangle.on.rectangle")
                }
                .disabled(store.photos.filter { !$0.isVideo }.isEmpty)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await store.refreshPhotos(isBackground: false) }
                    } label: {
                        Label("Làm mới dữ liệu", systemImage: "arrow.clockwise")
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
    }
}

private struct MemoriesHeroCard: View {
    let photo: PhotoItem
    @State private var image: UIImage?

    var body: some View {
        Color(white: 0.12)
            .frame(height: 240)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.35), .black.opacity(0.9)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Khoảnh khắc nổi bật")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .liquidGlassCapsule(tint: .purple)

                    Text(
                        photo.caption?.isEmpty == false
                            ? String(photo.caption!.prefix(60))
                            : "Ảnh mới nhất từ kho lưu trữ"
                    )
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)

                    Text("@\(photo.author ?? "Instagram") • \(photo.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .task(id: photo.messageId) {
                image = await MediaCacheManager.shared.loadThumbnail(for: photo)
            }
    }
}

private struct CreatorAvatarView: View {
    let photo: PhotoItem
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [.yellow, .pink, .purple],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    ),
                    lineWidth: 2.2
                )
                .frame(width: 64, height: 64)

            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(white: 0.16)
                        .overlay {
                            Image(systemName: "person.fill")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(Circle())
        }
        .task(id: photo.messageId) {
            image = await MediaCacheManager.shared.loadThumbnail(for: photo)
        }
    }
}

struct AlbumThumbSquare: View {
    let photo: PhotoItem
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Color(white: 0.14)
            .frame(width: size, height: size)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .task(id: photo.messageId) {
                image = await MediaCacheManager.shared.loadThumbnail(for: photo)
            }
    }
}
