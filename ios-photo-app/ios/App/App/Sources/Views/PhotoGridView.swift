import SwiftUI
import UIKit

struct PhotoGridView: View {
    @EnvironmentObject private var store: AppStore

    let groups: [DateGroup]
    let allFlatPhotos: [PhotoItem]
    let emptyTitle: String
    let emptySubtitle: String
    let emptySymbol: String

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        if groups.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: emptySymbol)
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 68, height: 68)
                    .darkFlatCard(cornerRadius: 34)

                Text(emptyTitle)
                    .font(.headline)
                    .foregroundStyle(.white)

                Text(emptySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 64)
        } else {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(group.dateTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(group.photos.count) ảnh")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(group.photos) { item in
                                PhotoThumbnailCell(
                                    photo: item,
                                    mediaRevision: store.mediaRevision,
                                    isSelectionMode: store.isSelectionMode,
                                    isSelected: store.selectedPhotoIds.contains(item.id),
                                    onTap: {
                                        if store.isSelectionMode {
                                            store.toggleSelectPhoto(item.id)
                                        } else {
                                            store.viewerContext = ViewerContext(
                                                photos: allFlatPhotos,
                                                initialPhotoId: item.id
                                            )
                                        }
                                    },
                                    onLongPress: {
                                        if !store.isSelectionMode {
                                            store.enterSelectionMode(initialId: item.id)
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PhotoThumbnailCell: View {
    let photo: PhotoItem
    var mediaRevision: Int = 0
    let isSelectionMode: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void

    @State private var image: UIImage?

    var body: some View {
        Color(white: 0.1)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: photo.isVideo ? "video" : "photo")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
            .overlay {
                if isSelected {
                    Color.blue.opacity(0.22)
                }
            }
            .overlay(alignment: .topTrailing) {
                if photo.isCarousel && !isSelectionMode {
                    Image(systemName: "square.on.square")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(5)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : .white.opacity(0.85), .blue)
                        .background(
                            Circle()
                                .fill(isSelected ? Color.blue : Color.black.opacity(0.45))
                                .padding(1)
                        )
                        .padding(6)
                } else if photo.isVideo {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                        Text(photo.formattedDuration)
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.65), in: Capsule())
                    .padding(5)
                }
            }
            .overlay {
                if isSelected {
                    Rectangle()
                        .strokeBorder(Color.blue, lineWidth: 2.5)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                onTap()
            }
            .onLongPressGesture(minimumDuration: 0.4) {
                onLongPress()
            }
            .task(id: "\(photo.messageId)-\(mediaRevision)") {
                if let cached = MediaCacheManager.shared.cachedThumbImage(for: photo.messageId) {
                    image = cached
                } else {
                    image = await MediaCacheManager.shared.loadThumbnail(for: photo)
                }
            }
    }
}
