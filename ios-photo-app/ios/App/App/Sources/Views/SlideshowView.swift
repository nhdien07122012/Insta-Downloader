import SwiftUI
import UIKit

struct SlideshowView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let context: SlideshowContext

    @State private var queue: [PhotoItem]
    @State private var currentIndex: Int = 0
    @State private var isPlaying: Bool = true
    @State private var speed: SlideshowSpeed
    @State private var kenBurnsEnabled: Bool
    @State private var loopEnabled: Bool = true
    @State private var uiVisible: Bool = true

    @State private var currentImage: UIImage? = nil
    @State private var isCurrentHD: Bool = false
    @State private var kenBurnsActive: Bool = false
    @State private var slideProgress: CGFloat = 0
    @State private var autoHideTask: Task<Void, Never>? = nil

    private let speedDefaultsKey = "slideshow_interval_seconds"
    private let kenBurnsDefaultsKey = "slideshow_ken_burns"

    init(context: SlideshowContext) {
        self.context = context
        _queue = State(initialValue: context.photos)

        let savedInterval = UserDefaults.standard.double(forKey: "slideshow_interval_seconds")
        let initialSpeed = SlideshowSpeed(rawValue: savedInterval) ?? .medium
        _speed = State(initialValue: initialSpeed)

        let hasKenBurnsSetting = UserDefaults.standard.object(forKey: "slideshow_ken_burns") != nil
        let initialKenBurns = hasKenBurnsSetting ? UserDefaults.standard.bool(forKey: "slideshow_ken_burns") : true
        _kenBurnsEnabled = State(initialValue: initialKenBurns)
    }

    private var currentPhoto: PhotoItem? {
        guard !queue.isEmpty else { return nil }
        let safeIdx = min(max(currentIndex, 0), queue.count - 1)
        return queue[safeIdx]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let photo = currentPhoto {
                slideshowCanvas(for: photo)
            }

            if uiVisible, let photo = currentPhoto {
                floatingControlsOverlay(for: photo)
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!uiVisible)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = isPlaying
            scheduleAutoHideControls()
        }
        .onChange(of: isPlaying) { _, playing in
            UIApplication.shared.isIdleTimerDisabled = playing
            if playing {
                scheduleAutoHideControls()
            } else {
                autoHideTask?.cancel()
            }
        }
        .onDisappear {
            autoHideTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .task(id: currentPhoto?.messageId) {
            await loadCurrentAndPreloadNext()
        }
        .task(id: "\(currentIndex)-\(isPlaying)-\(speed.rawValue)-\(queue.first?.id ?? "")") {
            await runSlideTimer()
        }
    }

    // MARK: - Slideshow Canvas

    @ViewBuilder
    private func slideshowCanvas(for photo: PhotoItem) -> some View {
        GeometryReader { geo in
            ZStack {
                if let currentImage {
                    Image(uiImage: currentImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 42)
                        .opacity(0.28)
                        .clipped()
                        .ignoresSafeArea()

                    Image(uiImage: currentImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
                        .scaleEffect(kenBurnsEnabled && kenBurnsActive ? 1.07 : 1.0)
                        .id(photo.id)
                        .transition(.opacity)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.22)) {
                    uiVisible.toggle()
                }
                if uiVisible && isPlaying {
                    scheduleAutoHideControls()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 30, coordinateSpace: .local)
                    .onEnded { value in
                        if value.translation.width < -50 {
                            advanceToNext(manual: true)
                        } else if value.translation.width > 50 {
                            goToPrevious()
                        }
                    }
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Floating Liquid Glass Chrome

    @ViewBuilder
    private func floatingControlsOverlay(for photo: PhotoItem) -> some View {
        VStack {
            LiquidGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                            Text("Đóng")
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
                        Text(
                            photo.author?.isEmpty == false
                                ? "@\(photo.author!)"
                                : context.title
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()

                        HStack(spacing: 5) {
                            Text("\(min(currentIndex + 1, queue.count)) / \(queue.count)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize()

                            if isCurrentHD {
                                Text("HD")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.green)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .liquidGlassCapsule()

                    Spacer()

                    Menu {
                        Menu {
                            ForEach(SlideshowSpeed.allCases) { option in
                                Button {
                                    speed = option
                                    UserDefaults.standard.set(option.rawValue, forKey: speedDefaultsKey)
                                    slideProgress = 0
                                } label: {
                                    Label(
                                        option.label,
                                        systemImage: speed == option ? "checkmark" : "timer"
                                    )
                                }
                            }
                        } label: {
                            Label("Tốc độ chuyển ảnh (\(speed.label))", systemImage: "timer")
                        }

                        Button {
                            kenBurnsEnabled.toggle()
                            UserDefaults.standard.set(kenBurnsEnabled, forKey: kenBurnsDefaultsKey)
                        } label: {
                            Label(
                                "Hiệu ứng chuyển động",
                                systemImage: kenBurnsEnabled ? "checkmark.circle.fill" : "sparkles"
                            )
                        }

                        Button {
                            loopEnabled.toggle()
                        } label: {
                            Label(
                                "Lặp lại vô hạn",
                                systemImage: loopEnabled ? "checkmark.circle.fill" : "repeat"
                            )
                        }

                        Divider()

                        Button {
                            reshuffleQueue()
                        } label: {
                            Label("Xáo trộn lại danh sách", systemImage: "shuffle")
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                    }
                    .liquidGlassCircle(interactive: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            VStack(spacing: 12) {
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(Color.pink)
                            .frame(width: max(barGeo.size.width * slideProgress, 0))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 36)

                LiquidGlassGroup(spacing: 14) {
                    HStack(spacing: 14) {
                        Button {
                            goToPrevious()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                        }
                        .liquidGlassCircle(interactive: true)

                        Button {
                            isPlaying.toggle()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                        }
                        .liquidGlassCircle(tint: .pink, interactive: true)

                        Button {
                            advanceToNext(manual: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                        }
                        .liquidGlassCircle(interactive: true)

                        Button {
                            reshuffleQueue()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                        }
                        .liquidGlassCircle(interactive: true)

                        Button {
                            store.toggleFavorite(photo)
                        } label: {
                            let fav = store.isFavorite(photo)
                            Image(systemName: fav ? "heart.fill" : "heart")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(fav ? .red : .white)
                                .frame(width: 44, height: 44)
                        }
                        .liquidGlassCircle(interactive: true)
                    }
                }
            }
            .padding(.bottom, 18)
        }
    }

    // MARK: - Playback, Loading & Preload

    private func loadCurrentAndPreloadNext() async {
        guard let photo = currentPhoto else { return }

        kenBurnsActive = false
        slideProgress = 0

        if let hd = MediaCacheManager.shared.cachedHDImage(for: photo.messageId) {
            withAnimation(.easeInOut(duration: 0.35)) {
                currentImage = hd
                isCurrentHD = true
            }
        } else {
            isCurrentHD = false
            if let thumb = await MediaCacheManager.shared.loadThumbnail(for: photo) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    currentImage = thumb
                }
            }
            _ = await store.ensureHDMedia(for: photo)
            if currentPhoto?.messageId == photo.messageId,
               let hdLoaded = await MediaCacheManager.shared.loadHDImage(for: photo) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    currentImage = hdLoaded
                    isCurrentHD = true
                }
            }
        }

        if kenBurnsEnabled && isPlaying {
            withAnimation(.linear(duration: speed.rawValue)) {
                kenBurnsActive = true
            }
        }

        // Preload next 2 photos in background
        for offset in 1...2 {
            let nextIdx = currentIndex + offset
            if nextIdx < queue.count {
                let target = queue[nextIdx]
                Task(priority: .utility) {
                    _ = await MediaCacheManager.shared.loadThumbnail(for: target)
                    _ = await store.ensureHDMedia(for: target)
                    _ = await MediaCacheManager.shared.loadHDImage(for: target)
                }
            }
        }
    }

    private func runSlideTimer() async {
        guard isPlaying, !queue.isEmpty else { return }
        slideProgress = 0
        let totalMs = max(speed.rawValue * 1000.0, 500.0)
        let tickNs: UInt64 = 50_000_000
        var elapsedMs = 0.0

        while !Task.isCancelled && isPlaying {
            try? await Task.sleep(nanoseconds: tickNs)
            if Task.isCancelled || !isPlaying { return }
            elapsedMs += 50.0
            slideProgress = min(CGFloat(elapsedMs / totalMs), 1.0)
            if elapsedMs >= totalMs {
                advanceToNext(manual: false)
                return
            }
        }
    }

    private func advanceToNext(manual: Bool) {
        guard !queue.isEmpty else { return }
        if manual && uiVisible && isPlaying {
            scheduleAutoHideControls()
        }

        if currentIndex + 1 < queue.count {
            withAnimation(.easeInOut(duration: 0.35)) {
                currentIndex += 1
            }
        } else if loopEnabled {
            let lastId = queue.last?.id
            var reshuffled = queue.shuffled()
            if reshuffled.count > 1 && reshuffled.first?.id == lastId {
                reshuffled.swapAt(0, reshuffled.count - 1)
            }
            withAnimation(.easeInOut(duration: 0.35)) {
                queue = reshuffled
                currentIndex = 0
            }
        } else {
            isPlaying = false
            slideProgress = 1.0
            withAnimation(.easeInOut(duration: 0.22)) {
                uiVisible = true
            }
        }
    }

    private func goToPrevious() {
        guard !queue.isEmpty else { return }
        if uiVisible && isPlaying {
            scheduleAutoHideControls()
        }

        withAnimation(.easeInOut(duration: 0.3)) {
            if currentIndex > 0 {
                currentIndex -= 1
            } else if loopEnabled {
                currentIndex = queue.count - 1
            }
        }
    }

    private func reshuffleQueue() {
        guard !queue.isEmpty else { return }
        let currentId = currentPhoto?.id
        var reshuffled = queue.shuffled()
        if reshuffled.count > 1 && reshuffled.first?.id == currentId {
            reshuffled.swapAt(0, reshuffled.count - 1)
        }
        withAnimation(.easeInOut(duration: 0.35)) {
            queue = reshuffled
            currentIndex = 0
        }
        slideProgress = 0
        store.showToast("Đã xáo trộn lại \(queue.count) ảnh", symbol: "shuffle")
        if isPlaying {
            scheduleAutoHideControls()
        }
    }

    private func scheduleAutoHideControls() {
        autoHideTask?.cancel()
        autoHideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled, isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                uiVisible = false
            }
        }
    }
}
