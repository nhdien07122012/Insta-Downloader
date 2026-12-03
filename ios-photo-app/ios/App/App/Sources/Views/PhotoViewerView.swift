import SwiftUI
import AVKit
import UIKit

struct PhotoViewerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let context: ViewerContext

    @State private var currentIndex: Int
    @State private var uiVisible: Bool = true
    @State private var isLoadingHD: Bool = false
    @State private var isCurrentHDReady: Bool = false
    @State private var showInfoSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var shareActivityItems: [Any] = []
    @State private var isShareSheetOpen: Bool = false

    init(context: ViewerContext) {
        self.context = context
        let idx = context.photos.firstIndex(where: { $0.id == context.initialPhotoId }) ?? 0
        _currentIndex = State(initialValue: idx)
    }

    private var activePhotos: [PhotoItem] {
        // Keep up-to-date list filtered against deletions
        let liveIds = Set(store.photos.map(\.id))
        let filtered = context.photos.filter { liveIds.contains($0.id) }
        return filtered.isEmpty ? context.photos : filtered
    }

    private var currentPhoto: PhotoItem? {
        let items = activePhotos
        guard !items.isEmpty else { return nil }
        let safeIdx = min(max(currentIndex, 0), items.count - 1)
        return items[safeIdx]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(activePhotos.enumerated()), id: \.element.id) { index, item in
                    Group {
                        if item.isVideo {
                            NativeVideoSlideView(
                                photo: item,
                                isActive: index == currentIndex,
                                onTapToggleUI: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        uiVisible.toggle()
                                    }
                                }
                            )
                        } else {
                            PhotoSlideView(
                                photo: item,
                                onTapToggleUI: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        uiVisible.toggle()
                                    }
                                }
                            )
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            if uiVisible, let photo = currentPhoto {
                viewerChromeOverlay(for: photo)
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!uiVisible)
        .task(id: currentPhoto?.messageId) {
            await preloadAdjacentHD()
        }
        .sheet(isPresented: $showInfoSheet) {
            if let photo = currentPhoto {
                PhotoInfoSheet(photo: photo)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $isShareSheetOpen) {
            ActivityViewController(activityItems: shareActivityItems)
        }
        .confirmationDialog(
            "Xóa ảnh này?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Xóa vĩnh viễn", role: .destructive) {
                deleteCurrentPhoto()
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Ảnh sẽ bị xóa khỏi bộ nhớ thiết bị và Kênh Telegram của bạn.")
        }
    }

    // MARK: - Floating Liquid Glass Chrome

    @ViewBuilder
    private func viewerChromeOverlay(for photo: PhotoItem) -> some View {
        VStack {
            LiquidGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Thư viện")
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    .liquidGlassCapsule(interactive: true)

                    Spacer()

                    VStack(spacing: 1) {
                        Text(photo.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                        Text("\(min(currentIndex + 1, activePhotos.count)) / \(activePhotos.count)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .liquidGlassCapsule()

                    Spacer()

                    Button {
                        Task { await shareCurrentPhoto(photo) }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                    }
                    .liquidGlassCircle(interactive: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            HStack {
                Spacer()
                if isLoadingHD {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text("Đang tải HD")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule()
                } else if isCurrentHDReady && !photo.isVideo {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(.green)
                        Text("HD")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule(tint: .green)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            Spacer()

            LiquidGlassGroup(spacing: 18) {
                HStack(spacing: 18) {
                    Button {
                        store.toggleFavorite(photo)
                    } label: {
                        let fav = store.isFavorite(photo)
                        Image(systemName: fav ? "heart.fill" : "heart")
                            .font(.title3)
                            .foregroundStyle(fav ? .red : .white)
                            .frame(width: 48, height: 48)
                    }
                    .liquidGlassCircle(interactive: true)

                    Button {
                        showInfoSheet = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                    }
                    .liquidGlassCircle(interactive: true)

                    Button {
                        Task { await saveCurrentToPhotosApp(photo) }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                    }
                    .liquidGlassCircle(interactive: true)

                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.title3)
                            .foregroundStyle(.red)
                            .frame(width: 48, height: 48)
                    }
                    .liquidGlassCircle(interactive: true)
                    .disabled(isDeleting)
                }
            }
            .padding(.bottom, 18)
        }
    }

    // MARK: - Actions & Preloading

    private func preloadAdjacentHD() async {
        guard let photo = currentPhoto else { return }
        if MediaCacheManager.shared.existingHDURL(for: photo.messageId, isVideo: photo.isVideo) != nil {
            isCurrentHDReady = true
            isLoadingHD = false
        } else {
            isCurrentHDReady = false
            isLoadingHD = true
            let url = await store.ensureHDMedia(for: photo)
            if currentPhoto?.messageId == photo.messageId {
                isLoadingHD = false
                isCurrentHDReady = url != nil
            }
        }

        let items = activePhotos
        if currentIndex + 1 < items.count {
            let next = items[currentIndex + 1]
            if !next.isVideo {
                Task(priority: .utility) {
                    _ = await store.ensureHDMedia(for: next)
                }
            }
        }
        if currentIndex - 1 >= 0 {
            let prev = items[currentIndex - 1]
            if !prev.isVideo {
                Task(priority: .utility) {
                    _ = await store.ensureHDMedia(for: prev)
                }
            }
        }
    }

    private func saveCurrentToPhotosApp(_ photo: PhotoItem) async {
        store.showToast(
            photo.isVideo ? "Đang lưu video vào Thư viện Ảnh..." : "Đang lưu ảnh HD vào Thư viện Ảnh...",
            symbol: "square.and.arrow.down"
        )
        let hdURL = await store.ensureHDMedia(for: photo)
        do {
            if photo.isVideo {
                if let url = hdURL, url.isFileURL {
                    try await MediaCacheManager.shared.saveToPhotoLibrary(imageURL: nil, image: nil, videoURL: url)
                } else if let url = hdURL {
                    let (temp, _) = try await URLSession.shared.download(from: url)
                    let mp4Temp = FileManager.default.temporaryDirectory.appendingPathComponent("save_\(photo.messageId).mp4")
                    try? FileManager.default.removeItem(at: mp4Temp)
                    try FileManager.default.moveItem(at: temp, to: mp4Temp)
                    try await MediaCacheManager.shared.saveToPhotoLibrary(imageURL: nil, image: nil, videoURL: mp4Temp)
                }
            } else {
                let hdImg = await MediaCacheManager.shared.loadHDImage(for: photo)
                let fallbackThumb = await MediaCacheManager.shared.loadThumbnail(for: photo)
                if let fileUrl = hdURL, fileUrl.isFileURL {
                    try await MediaCacheManager.shared.saveToPhotoLibrary(imageURL: fileUrl, image: nil, videoURL: nil)
                } else if let img = hdImg ?? fallbackThumb {
                    try await MediaCacheManager.shared.saveToPhotoLibrary(imageURL: nil, image: img, videoURL: nil)
                }
            }
            store.showToast("Đã lưu vào Thư viện Ảnh iPhone", symbol: "checkmark.circle.fill")
        } catch {
            store.showToast("Không thể lưu: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
        }
    }

    private func shareCurrentPhoto(_ photo: PhotoItem) async {
        let hdURL = await store.ensureHDMedia(for: photo)
        var items: [Any] = []
        if let hdURL {
            if hdURL.isFileURL {
                items.append(hdURL)
            } else if !photo.isVideo, let img = await MediaCacheManager.shared.loadHDImage(for: photo) {
                items.append(img)
            }
        }
        if items.isEmpty, let img = MediaCacheManager.shared.cachedThumbImage(for: photo.messageId) {
            items.append(img)
        }
        if let orig = photo.originalUrl, let url = URL(string: orig) {
            items.append(url)
        }
        guard !items.isEmpty else { return }
        shareActivityItems = items
        isShareSheetOpen = true
    }

    private func deleteCurrentPhoto() {
        guard let photo = currentPhoto else { return }
        isDeleting = true
        Task {
            do {
                try await store.deleteSinglePhoto(photo)
                if activePhotos.isEmpty {
                    dismiss()
                } else {
                    currentIndex = min(currentIndex, max(activePhotos.count - 1, 0))
                }
            } catch {
                store.showToast("Lỗi xóa ảnh: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
            }
            isDeleting = false
        }
    }
}

// MARK: - Single Photo Slide (Zero-Flicker Layered Thumbnail -> HD + UIScrollView Pinch/Pan)

private struct PhotoSlideView: View {
    @EnvironmentObject private var store: AppStore
    let photo: PhotoItem
    let onTapToggleUI: () -> Void

    @State private var displayImage: UIImage?

    var body: some View {
        ZoomablePhotoView(image: displayImage, onSingleTap: onTapToggleUI)
            .ignoresSafeArea()
            .task(id: photo.messageId) {
                if let hd = MediaCacheManager.shared.cachedHDImage(for: photo.messageId) {
                    displayImage = hd
                    return
                }
                if let thumb = await MediaCacheManager.shared.loadThumbnail(for: photo) {
                    displayImage = thumb
                }
                _ = await store.ensureHDMedia(for: photo)
                if let hdLoaded = await MediaCacheManager.shared.loadHDImage(for: photo) {
                    displayImage = hdLoaded
                }
            }
    }
}

private struct ZoomablePhotoView: UIViewRepresentable {
    let image: UIImage?
    let onSingleTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSingleTap: onSingleTap)
    }

    func makeUIView(context: Context) -> ZoomContainerScrollView {
        let scrollView = ZoomContainerScrollView()
        scrollView.backgroundColor = .black
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.5
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.panGestureRecognizer.isEnabled = false

        let imageView = scrollView.imageView
        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        return scrollView
    }

    func updateUIView(_ scrollView: ZoomContainerScrollView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        if scrollView.imageView.image !== image {
            scrollView.zoomScale = 1.0
            scrollView.panGestureRecognizer.isEnabled = false
            scrollView.imageView.image = image
            scrollView.setNeedsLayout()
        }
    }

    final class ZoomContainerScrollView: UIScrollView {
        let imageView: UIImageView = {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFit
            return iv
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(imageView)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if zoomScale == 1.0 && bounds.size != .zero {
                imageView.frame = bounds
                contentSize = bounds.size
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: ZoomContainerScrollView?
        weak var imageView: UIImageView?
        var onSingleTap: () -> Void

        init(onSingleTap: @escaping () -> Void) {
            self.onSingleTap = onSingleTap
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1.02
            guard let imageView else { return }
            let offsetX = max((scrollView.bounds.width - scrollView.contentSize.width) * 0.5, 0)
            let offsetY = max((scrollView.bounds.height - scrollView.contentSize.height) * 0.5, 0)
            imageView.center = CGPoint(
                x: scrollView.contentSize.width * 0.5 + offsetX,
                y: scrollView.contentSize.height * 0.5 + offsetY
            )
        }

        @objc func handleSingleTap() {
            onSingleTap()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.1 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let size = CGSize(
                    width: scrollView.bounds.width / 2.5,
                    height: scrollView.bounds.height / 2.5
                )
                let origin = CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
                scrollView.zoom(to: CGRect(origin: origin, size: size), animated: true)
            }
        }
    }
}

// MARK: - Native Video Slide

private struct NativeVideoSlideView: View {
    @EnvironmentObject private var store: AppStore
    let photo: PhotoItem
    let isActive: Bool
    let onTapToggleUI: () -> Void

    @State private var player: AVPlayer?
    @State private var posterImage: UIImage?
    @State private var isLoadingVideo: Bool = true

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                Color.black
                    .overlay {
                        if let posterImage {
                            Image(uiImage: posterImage)
                                .resizable()
                                .scaledToFit()
                        }
                    }
                    .overlay {
                        if isLoadingVideo {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("Đang tải video HD...")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .liquidGlassCapsule()
                        }
                    }
                    .onTapGesture {
                        onTapToggleUI()
                    }
            }
        }
        .task(id: photo.messageId) {
            posterImage = await MediaCacheManager.shared.loadThumbnail(for: photo)
            isLoadingVideo = true
            if let url = await store.ensureHDMedia(for: photo) {
                let av = AVPlayer(url: url)
                player = av
                if isActive {
                    av.play()
                }
            }
            isLoadingVideo = false
        }
        .onChange(of: isActive) { _, active in
            if active {
                player?.play()
            } else {
                player?.pause()
            }
        }
        .onDisappear {
            player?.pause()
        }
    }
}

// MARK: - Photo Info Sheet (No Nested Glass)

private struct PhotoInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let photo: PhotoItem

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let author = photo.author, !author.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Tác giả \(photo.platformDisplayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("@\(author)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .darkFlatCard(cornerRadius: 14)
                    }

                    if let caption = photo.caption, !caption.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nội dung bài viết")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(caption)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .darkFlatCard(cornerRadius: 14)
                    }

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Ngày lưu trữ")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(photo.date.formatted(date: .long, time: .omitted))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .darkFlatCard(cornerRadius: 14)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mã tin nhắn")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("#\(photo.messageId)")
                                .font(.caption.weight(.semibold).monospaced())
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .darkFlatCard(cornerRadius: 14)
                    }

                    if let orig = photo.originalUrl, let url = URL(string: orig) {
                        Link(destination: url) {
                            Label(
                                "Mở bài viết gốc trên \(photo.platformDisplayName)",
                                systemImage: "arrow.up.right.square"
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .liquidGlassButton(prominent: true, tint: photo.isTwitter ? .gray : .pink)
                        .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Color.black)
            .navigationTitle(photo.isVideo ? "Chi tiết Video" : "Chi tiết Ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - UIKit Share Sheet Wrapper

struct ActivityViewController: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
