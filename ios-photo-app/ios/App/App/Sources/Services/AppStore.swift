import Foundation
import SwiftUI
import UIKit

enum RestoreConfigResult {
    case success(TelegramConfig)
    case failure(String)
}

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    @Published var selectedTab: AppTab = .library
    @Published var photos: [PhotoItem] = []
    @Published var config: TelegramConfig = .defaultConfig
    @Published var favorites: Set<String> = []
    @Published var activeFilter: LibraryFilter = .all
    @Published var searchQuery: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    @Published var toastMessage: String? = nil
    @Published var toastSymbol: String = "checkmark.circle.fill"
    @Published var clipboardPromptURL: String? = nil

    @Published var isSelectionMode: Bool = false
    @Published var selectedPhotoIds: Set<String> = []
    @Published var isBatchDeleteAlertOpen: Bool = false
    @Published var isBatchDeleting: Bool = false

    @Published var isAddSheetOpen: Bool = false
    @Published var pendingAddURL: String = ""
    @Published var viewerContext: ViewerContext? = nil
    @Published var slideshowContext: SlideshowContext? = nil
    @Published var cacheStats: CacheStats = CacheStats(count: 0, sizeMB: "0")
    @Published var isVersionAlertOpen: Bool = false
    @Published var albumNavPath = NavigationPath()
    @Published var mediaRevision: Int = 0
    @Published var hasMoreHistory: Bool = true
    @Published var isLoadingOlder: Bool = false

    private weak var engine: HeadlessEngineViewController?
    private var toastTask: Task<Void, Never>?
    private var oldestScannedMessageId: Int? = nil
    private var backgroundHistoryTask: Task<Void, Never>? = nil

    private init() {
        let meta = MediaCacheManager.shared.loadMetadata()
        self.photos = meta.photos
        self.favorites = meta.favorites
        if let savedConfig = meta.config {
            self.config = savedConfig
        }
        self.cacheStats = MediaCacheManager.shared.diskCacheStats()
        loadHistoryCursor(for: self.config.channelId)
    }

    func attachEngine(_ engine: HeadlessEngineViewController) {
        self.engine = engine
        engine.onReady = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.bootstrapFromEngine()
            }
        }
        if engine.isEngineReady {
            Task { @MainActor [weak self] in
                await self?.bootstrapFromEngine()
            }
        }
    }

    // MARK: - Computed Collections

    var filteredPhotos: [PhotoItem] {
        if selectedTab == .search {
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return photos }
            return photos.filter { item in
                (item.author?.lowercased().contains(q) ?? false) ||
                (item.caption?.lowercased().contains(q) ?? false) ||
                (item.originalUrl?.lowercased().contains(q) ?? false)
            }
        }

        switch activeFilter {
        case .all:
            return photos
        case .video:
            return photos.filter { $0.isVideo }
        case .today:
            let todayStart = Calendar.current.startOfDay(for: Date())
            return photos.filter { $0.date >= todayStart }
        case .thisWeek:
            let weekAgo = Date().addingTimeInterval(-7 * 86400)
            return photos.filter { $0.date >= weekAgo }
        case .favorites:
            return photos.filter { isFavorite($0) }
        case .album:
            return photos.filter { $0.isCarousel }
        }
    }

    var groupedPhotos: [DateGroup] {
        let items = filteredPhotos
        guard !items.isEmpty else { return [] }

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let yesterdayStart = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "d MMMM, yyyy"

        var orderedTitles: [String] = []
        var bucket: [String: [PhotoItem]] = [:]

        for photo in items {
            let pDay = cal.startOfDay(for: photo.date)
            let title: String
            if pDay >= todayStart {
                title = "Hôm nay"
            } else if pDay >= yesterdayStart {
                title = "Hôm qua"
            } else {
                title = formatter.string(from: photo.date)
            }

            if bucket[title] == nil {
                orderedTitles.append(title)
                bucket[title] = []
            }
            bucket[title]?.append(photo)
        }

        return orderedTitles.map { DateGroup(dateTitle: $0, photos: bucket[$0] ?? []) }
    }

    var postAlbums: [PostAlbum] {
        var orderedKeys: [String] = []
        var grouped: [String: [PhotoItem]] = [:]

        for item in photos {
            let key: String
            if let orig = item.originalUrl, !orig.isEmpty {
                key = orig
            } else if let gid = item.groupedId, !gid.isEmpty {
                key = "group-\(gid)"
            } else {
                key = "single-\(item.messageId)"
            }

            if grouped[key] == nil {
                orderedKeys.append(key)
                grouped[key] = []
            }
            grouped[key]?.append(item)
        }

        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "vi_VN")
        dateFmt.dateStyle = .short

        return orderedKeys.compactMap { key in
            guard let items = grouped[key], let first = items.first else { return nil }
            let title: String
            if let author = first.author, !author.isEmpty {
                title = "@\(author)"
            } else if let caption = first.caption, !caption.isEmpty {
                title = String(caption.prefix(35)) + (caption.count > 35 ? "..." : "")
            } else {
                title = "Bài viết \(dateFmt.string(from: first.date))"
            }

            return PostAlbum(
                id: key,
                title: title,
                originalUrl: first.originalUrl,
                author: first.author?.isEmpty == false ? first.author! : "Instagram",
                date: first.date,
                coverPhoto: first,
                photos: items
            )
        }
    }

    var featuredCreators: [FeaturedCreator] {
        var counts: [String: (count: Int, cover: PhotoItem)] = [:]
        for item in photos {
            guard let author = item.author, !author.isEmpty else { continue }
            if let existing = counts[author] {
                counts[author] = (existing.count + 1, existing.cover)
            } else {
                counts[author] = (1, item)
            }
        }
        return counts
            .map { FeaturedCreator(author: $0.key, count: $0.value.count, coverPhoto: $0.value.cover) }
            .sorted { $0.count > $1.count }
            .prefix(10)
            .map { $0 }
    }

    var allFilteredSelected: Bool {
        let items = filteredPhotos
        return !items.isEmpty && selectedPhotoIds.count >= items.count
    }

    // MARK: - Bootstrap & Sync

    func bootstrapFromEngine() async {
        guard let engine else { return }
        let existingIds = MediaCacheManager.shared.existingThumbMessageIds()
        do {
            let res = try await engine.invoke(
                method: "bootstrap",
                params: ["existingThumbIds": existingIds]
            )
            await applyBootstrapResponse(res)

            if config.isLoggedIn || !(config.sessionString ?? "").isEmpty {
                await refreshPhotos(isBackground: true)
            }
        } catch {
            // Keep locally cached native metadata if JS bootstrap had an issue
        }
    }

    func refreshPhotos(isBackground: Bool = false) async {
        guard let engine else { return }
        if !isBackground {
            isLoading = true
        }
        errorMessage = nil
        let existingIds = MediaCacheManager.shared.existingThumbMessageIds()

        do {
            let res = try await engine.invoke(
                method: "fetchChannelPhotosPage",
                params: [
                    "limit": 100,
                    "existingThumbIds": existingIds,
                    "config": config.toDictionary(),
                ]
            )
            await MediaCacheManager.shared.flushPendingWrites()
            if let rawPhotos = res["photos"] {
                let parsed = decodePhotos(from: rawPhotos)
                if !parsed.isEmpty || config.isLoggedIn {
                    photos = parsed
                    mediaRevision += 1
                }
            }
            if oldestScannedMessageId == nil {
                if let oldest = res["oldestMessageId"] as? Int, oldest > 0 {
                    oldestScannedMessageId = oldest
                }
                hasMoreHistory = res["hasMore"] as? Bool ?? false
                saveHistoryCursor(for: config.channelId)
            }
            updateCacheStats(from: res["cacheStats"])
            persistNativeMetadata()
        } catch {
            let msg = error.localizedDescription
            if msg.contains("CHUA_DANG_NHAP") {
                errorMessage = "Chưa đăng nhập Telegram cá nhân. Vui lòng vào Cài đặt để kết nối."
            } else if !isBackground || photos.isEmpty {
                errorMessage = msg
            }
        }
        isLoading = false

        if hasMoreHistory && (config.isLoggedIn || !(config.sessionString ?? "").isEmpty) {
            startBackgroundHistorySync(forceRestart: false)
        }
    }

    func loadMoreOlderPhotos() async {
        guard !isLoadingOlder, hasMoreHistory, let engine else { return }
        guard let cursor = oldestScannedMessageId ?? photos.map(\.messageId).min(), cursor > 1 else {
            hasMoreHistory = false
            saveHistoryCursor(for: config.channelId)
            return
        }

        isLoadingOlder = true
        defer { isLoadingOlder = false }

        let existingIds = MediaCacheManager.shared.existingThumbMessageIds()
        do {
            let res = try await engine.invoke(
                method: "fetchChannelPhotosPage",
                params: [
                    "limit": 100,
                    "offsetId": cursor,
                    "existingThumbIds": existingIds,
                    "config": config.toDictionary(),
                ]
            )
            await MediaCacheManager.shared.flushPendingWrites()
            if let rawPhotos = res["photos"] {
                let parsed = decodePhotos(from: rawPhotos)
                if !parsed.isEmpty {
                    photos = parsed
                    mediaRevision += 1
                }
            }

            let newOldest = res["oldestMessageId"] as? Int
            let serverHasMore = res["hasMore"] as? Bool ?? false
            if let newOldest, newOldest > 0, newOldest < cursor {
                oldestScannedMessageId = newOldest
                hasMoreHistory = serverHasMore
            } else {
                hasMoreHistory = false
            }
            saveHistoryCursor(for: config.channelId)
            updateCacheStats(from: res["cacheStats"])
            persistNativeMetadata()
        } catch {
            if photos.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
    }

    func startBackgroundHistorySync(forceRestart: Bool = false) {
        guard config.isLoggedIn || !(config.sessionString ?? "").isEmpty else { return }

        if forceRestart {
            backgroundHistoryTask?.cancel()
            backgroundHistoryTask = nil
            clearHistoryCursor(for: config.channelId)
            showToast("Đang đồng bộ toàn bộ lịch sử kênh...", symbol: "clock.arrow.circlepath")
        } else if backgroundHistoryTask != nil {
            return
        }

        backgroundHistoryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.backgroundHistoryTask = nil }

            if forceRestart {
                await self.refreshPhotos(isBackground: false)
            }

            var pageCount = 0
            while !Task.isCancelled && self.hasMoreHistory && pageCount < 50 {
                pageCount += 1
                await self.loadMoreOlderPhotos()
                if Task.isCancelled || !self.hasMoreHistory {
                    break
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }

            if forceRestart && !Task.isCancelled && !self.hasMoreHistory {
                self.showToast("Đã đồng bộ toàn bộ \(self.photos.count) ảnh và video", symbol: "checkmark.circle.fill")
            }
        }
    }

    private func historyCursorKey(for channelId: String) -> String {
        "history_cursor_\(channelId)"
    }

    private func historyCompleteKey(for channelId: String) -> String {
        "history_complete_\(channelId)"
    }

    private func loadHistoryCursor(for channelId: String) {
        let isComplete = UserDefaults.standard.bool(forKey: historyCompleteKey(for: channelId))
        hasMoreHistory = !isComplete
        let saved = UserDefaults.standard.integer(forKey: historyCursorKey(for: channelId))
        oldestScannedMessageId = saved > 0 ? saved : nil
    }

    private func saveHistoryCursor(for channelId: String) {
        if let oldest = oldestScannedMessageId, oldest > 0 {
            UserDefaults.standard.set(oldest, forKey: historyCursorKey(for: channelId))
        } else {
            UserDefaults.standard.removeObject(forKey: historyCursorKey(for: channelId))
        }
        UserDefaults.standard.set(!hasMoreHistory, forKey: historyCompleteKey(for: channelId))
    }

    private func clearHistoryCursor(for channelId: String) {
        UserDefaults.standard.removeObject(forKey: historyCursorKey(for: channelId))
        UserDefaults.standard.removeObject(forKey: historyCompleteKey(for: channelId))
        oldestScannedMessageId = nil
        hasMoreHistory = true
    }

    func ensureHDMedia(for photo: PhotoItem) async -> URL? {
        if let local = MediaCacheManager.shared.existingHDURL(for: photo.messageId, isVideo: photo.isVideo) {
            return local
        }
        if let engine {
            do {
                let res = try await engine.invoke(
                    method: "fetchFullResolution",
                    params: [
                        "messageId": photo.messageId,
                        "config": config.toDictionary(),
                    ]
                )
                let ext = (res["ext"] as? String) ?? (photo.isVideo ? "mp4" : "jpg")
                await MediaCacheManager.shared.flushPendingWrites()
                if let diskUrl = MediaCacheManager.shared.existingHDURL(for: photo.messageId, isVideo: ext == "mp4") {
                    return diskUrl
                }
                if let remoteUrl = res["remoteUrl"] as? String, let url = URL(string: remoteUrl) {
                    return url
                }
            } catch {
                // Fallback below
            }
        }
        if let remoteUrl = photo.remoteUrl, let url = URL(string: remoteUrl) {
            return url
        }
        return nil
    }

    // MARK: - Favorites & Selection

    func startRandomSlideshow(
        from sourcePhotos: [PhotoItem]? = nil,
        title: String = "Trình chiếu ngẫu nhiên"
    ) {
        let candidates = (sourcePhotos ?? photos).filter { !$0.isVideo }
        guard !candidates.isEmpty else {
            showToast("Chưa có ảnh nào để trình chiếu", symbol: "photo.on.rectangle.angled")
            return
        }
        slideshowContext = SlideshowContext(
            title: title,
            photos: candidates.shuffled()
        )
    }

    func isFavorite(_ photo: PhotoItem) -> Bool {
        favorites.contains(photo.id) || favorites.contains(String(photo.messageId))
    }

    func toggleFavorite(_ photo: PhotoItem) {
        let wasFav = isFavorite(photo)
        if wasFav {
            favorites.remove(photo.id)
            favorites.remove(String(photo.messageId))
            showToast("Đã xóa khỏi Mục yêu thích", symbol: "heart.slash")
        } else {
            favorites.insert(photo.id)
            showToast("Đã thêm vào Mục yêu thích", symbol: "heart.fill")
        }
        persistNativeMetadata()
        Task {
            try? await engine?.invoke(
                method: "saveFavorites",
                params: ["favorites": Array(favorites)]
            )
        }
    }

    func enterSelectionMode(initialId: String? = nil) {
        isSelectionMode = true
        if let initialId {
            selectedPhotoIds = [initialId]
        } else {
            selectedPhotoIds = []
        }
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
    }

    func exitSelectionMode() {
        isSelectionMode = false
        selectedPhotoIds = []
    }

    func toggleSelectPhoto(_ id: String) {
        if selectedPhotoIds.contains(id) {
            selectedPhotoIds.remove(id)
        } else {
            selectedPhotoIds.insert(id)
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }
    }

    func toggleSelectAll() {
        let items = filteredPhotos
        if selectedPhotoIds.count >= items.count {
            selectedPhotoIds = []
        } else {
            selectedPhotoIds = Set(items.map(\.id))
        }
    }

    func deleteSelectedPhotos() async {
        guard !selectedPhotoIds.isEmpty else { return }
        isBatchDeleting = true

        let targets = photos.filter { selectedPhotoIds.contains($0.id) }
        let messageIds = Array(Set(targets.map(\.messageId)))
        let idsSnapshot = selectedPhotoIds

        MediaCacheManager.shared.removeMedia(messageIds: messageIds)
        photos.removeAll { idsSnapshot.contains($0.id) }
        persistNativeMetadata()

        do {
            let res = try await engine?.invoke(
                method: "deletePhotos",
                params: [
                    "messageIds": messageIds,
                    "config": config.toDictionary(),
                ]
            )
            updateCacheStats(from: res?["cacheStats"])
            showToast("Đã xóa \(targets.count) ảnh thành công", symbol: "trash.fill")
        } catch {
            showToast("Có lỗi khi xóa ảnh trên Telegram", symbol: "exclamationmark.triangle.fill")
        }

        isBatchDeleting = false
        isBatchDeleteAlertOpen = false
        isSelectionMode = false
        selectedPhotoIds = []
    }

    func deleteSinglePhoto(_ photo: PhotoItem) async throws {
        MediaCacheManager.shared.removeMedia(messageIds: [photo.messageId])
        photos.removeAll { $0.messageId == photo.messageId }
        persistNativeMetadata()

        let res = try await engine?.invoke(
            method: "deletePhotos",
            params: [
                "messageIds": [photo.messageId],
                "config": config.toDictionary(),
            ]
        )
        updateCacheStats(from: res?["cacheStats"])
        showToast("Đã xóa ảnh thành công", symbol: "trash.fill")
    }

    // MARK: - Settings, Auth, Link & Scan

    func saveConfig(_ newConfig: TelegramConfig) async {
        let channelChanged = config.channelId != newConfig.channelId
        config = newConfig
        if channelChanged {
            backgroundHistoryTask?.cancel()
            backgroundHistoryTask = nil
            clearHistoryCursor(for: newConfig.channelId)
        } else {
            loadHistoryCursor(for: newConfig.channelId)
        }
        persistNativeMetadata()
        _ = try? await engine?.invoke(
            method: "saveConfig",
            params: ["config": newConfig.toDictionary()]
        )
    }

    func requestOTP(phone: String) async throws -> String {
        guard let engine else {
            throw NSError(domain: "InstaPhotos", code: -1, userInfo: [NSLocalizedDescriptionKey: "Engine chưa sẵn sàng"])
        }
        let res = try await engine.invoke(
            method: "requestTelegramCode",
            params: [
                "apiId": config.apiId,
                "apiHash": config.apiHash,
                "phoneNumber": phone,
            ]
        )
        return (res["phoneCodeHash"] as? String) ?? ""
    }

    func verifyOTP(
        phone: String,
        phoneCodeHash: String,
        code: String,
        password: String?
    ) async throws -> String {
        guard let engine else {
            throw NSError(domain: "InstaPhotos", code: -1, userInfo: [NSLocalizedDescriptionKey: "Engine chưa sẵn sàng"])
        }
        var params: [String: Any] = [
            "phoneNumber": phone,
            "phoneCodeHash": phoneCodeHash,
            "code": code,
        ]
        if let password, !password.isEmpty {
            params["password"] = password
        }
        let res = try await engine.invoke(method: "verifyTelegramCode", params: params)
        let session = (res["sessionString"] as? String) ?? ""
        var updated = config
        updated.phoneNumber = phone
        updated.sessionString = session
        updated.isLoggedIn = true
        await saveConfig(updated)
        return session
    }

    func logout() async {
        backgroundHistoryTask?.cancel()
        backgroundHistoryTask = nil
        _ = try? await engine?.invoke(method: "logoutTelegram")
        var updated = config
        updated.sessionString = ""
        updated.isLoggedIn = false
        await saveConfig(updated)
        showToast("Đã đăng xuất tài khoản Telegram", symbol: "rectangle.portrait.and.arrow.right")
    }

    func sendMediaLink(_ url: String) async throws {
        guard let engine else {
            throw NSError(domain: "InstaPhotos", code: -1, userInfo: [NSLocalizedDescriptionKey: "Engine chưa sẵn sàng"])
        }
        _ = try await engine.invoke(
            method: "sendMediaLink",
            params: [
                "url": url,
                "config": config.toDictionary(),
            ]
        )
    }

    func triggerScan(limit: Int = 20) async -> Bool {
        guard let engine else { return false }
        do {
            let res = try await engine.invoke(
                method: "triggerScan",
                params: [
                    "limit": limit,
                    "config": config.toDictionary(),
                ]
            )
            let ok = res["ok"] as? Bool ?? false
            if ok {
                showToast("Đã gửi lệnh /scan \(limit) đến kênh", symbol: "antenna.radiowaves.left.and.right")
            } else {
                showToast("Cần đăng nhập Telegram cá nhân trước", symbol: "exclamationmark.triangle")
            }
            return ok
        } catch {
            showToast("Gặp lỗi khi gửi lệnh /scan", symbol: "exclamationmark.triangle")
            return false
        }
    }

    func clearCache() async {
        backgroundHistoryTask?.cancel()
        backgroundHistoryTask = nil
        clearHistoryCursor(for: config.channelId)
        MediaCacheManager.shared.clearAllDiskCache()
        _ = try? await engine?.invoke(method: "clearCache")
        photos = []
        cacheStats = CacheStats(count: 0, sizeMB: "0")
        persistNativeMetadata()
        showToast("Đã dọn dẹp sạch bộ nhớ đệm", symbol: "trash")
    }

    // MARK: - Backup & Restore

    func makeBackupJSONData() -> Data? {
        let fmt = ISO8601DateFormatter()
        let payload = BackupPayload(
            app: "InstaPhotos",
            version: "2.0.0",
            exportedAt: fmt.string(from: Date()),
            config: config
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(payload)
    }

    func exportBackupFileURL() -> URL? {
        guard let data = makeBackupJSONData() else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let fileName = "instaphotos-backup-\(df.string(from: Date())).json"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            return nil
        }
    }

    func restoreConfigFromString(_ rawText: String) async -> RestoreConfigResult {
        guard let data = rawText.data(using: .utf8) else {
            return .failure("Dữ liệu văn bản không phải mã UTF-8 hợp lệ.")
        }
        return await restoreConfigFromJSONData(data)
    }

    func restoreConfigFromJSONData(_ data: Data) async -> RestoreConfigResult {
        let rawString =
            String(data: data, encoding: .utf8) ??
            String(data: data, encoding: .utf16) ??
            String(data: data, encoding: .isoLatin1)

        guard let rawString else {
            return .failure("Không thể giải mã nội dung file sao lưu.")
        }

        let cleanedText = rawString
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let parsedObject = parseJSONObject(from: cleanedText)
        guard let obj = parsedObject else {
            return .failure("File không đúng định dạng JSON sao lưu.")
        }

        let cfgDict = (obj["config"] as? [String: Any]) ?? obj
        let apiId = extractString(cfgDict, keys: ["apiId", "api_id"])
        let apiHash = extractString(cfgDict, keys: ["apiHash", "api_hash"])

        guard !apiId.isEmpty || !apiHash.isEmpty else {
            return .failure("File không hợp lệ: không tìm thấy API ID hoặc API Hash.")
        }

        let botToken = extractString(cfgDict, keys: ["botToken", "bot_token"])
        let channelId = extractString(cfgDict, keys: ["channelId", "channel_id"])
        let phoneNumber = extractString(cfgDict, keys: ["phoneNumber", "phone_number", "phone"])
        let sessionString = extractString(cfgDict, keys: ["sessionString", "session_string", "session"])

        let restored = TelegramConfig(
            apiId: apiId,
            apiHash: apiHash,
            botToken: botToken.isEmpty ? config.botToken : botToken,
            channelId: channelId.isEmpty ? config.channelId : channelId,
            phoneNumber: phoneNumber,
            sessionString: sessionString,
            isLoggedIn: !sessionString.isEmpty
        )

        await saveConfig(restored)
        showToast("Khôi phục cấu hình thành công", symbol: "icloud.and.arrow.down.fill")
        await refreshPhotos(isBackground: false)
        return .success(restored)
    }

    private func parseJSONObject(from text: String) -> [String: Any]? {
        if let directData = text.data(using: .utf8),
           let direct = try? JSONSerialization.jsonObject(with: directData) as? [String: Any] {
            return direct
        }
        guard let startIdx = text.firstIndex(of: "{"),
              let endIdx = text.lastIndex(of: "}"),
              startIdx < endIdx else {
            return nil
        }
        let slice = String(text[startIdx...endIdx])
        guard let sliceData = slice.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: sliceData) as? [String: Any]
    }

    private func extractString(_ dict: [String: Any], keys: [String]) -> String {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull) else { continue }
            if let str = raw as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
                continue
            }
            if raw is Bool {
                continue
            }
            if let num = raw as? NSNumber {
                return String(num.int64Value)
            }
        }
        return ""
    }

    // MARK: - Deep Link & Clipboard

    func openAddSheet(initialURL: String = "") {
        pendingAddURL = initialURL
        isAddSheetOpen = true
    }

    func handleIncomingURL(_ url: URL) {
        let raw = url.absoluteString
        var target = ""
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let qUrl = comps.queryItems?.first(where: { $0.name == "url" })?.value {
            target = qUrl
        } else if raw.contains("instagram.com") || raw.contains("twitter.com") || raw.contains("x.com") {
            if let range = raw.range(of: "https?://[^\\s\"']+", options: .regularExpression) {
                target = String(raw[range])
            } else if let idx = raw.range(of: "instagram.com")?.lowerBound
                ?? raw.range(of: "twitter.com")?.lowerBound
                ?? raw.range(of: "x.com")?.lowerBound {
                target = "https://" + String(raw[idx...])
            }
        }

        if !target.isEmpty {
            openAddSheet(initialURL: target)
        }
    }

    func checkClipboardForMediaLink() {
        guard UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings,
              let value = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return
        }

        let isMediaLink =
            value.contains("instagram.com/p/") ||
            value.contains("instagram.com/reel/") ||
            value.contains("instagram.com/share/") ||
            value.contains("twitter.com/") ||
            value.contains("x.com/")

        guard isMediaLink else { return }
        let lastProcessed = UserDefaults.standard.string(forKey: "last_clipboard_media")
        if lastProcessed != value {
            clipboardPromptURL = value
        }
    }

    func dismissClipboardPrompt(andDownload: Bool) {
        guard let url = clipboardPromptURL else { return }
        UserDefaults.standard.set(url, forKey: "last_clipboard_media")
        clipboardPromptURL = nil
        if andDownload {
            openAddSheet(initialURL: url)
        }
    }

    // MARK: - Helpers

    func showToast(_ message: String, symbol: String = "checkmark.circle.fill") {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.25)) {
            toastMessage = message
            toastSymbol = symbol
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }

    private func applyBootstrapResponse(_ res: [String: Any]) async {
        if let cfgDict = res["config"] as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: cfgDict),
           let decodedConfig = try? JSONDecoder().decode(TelegramConfig.self, from: data) {
            let decodedHasCredentials = !decodedConfig.apiId.isEmpty || !decodedConfig.apiHash.isEmpty
            let nativeHasCredentials = !config.apiId.isEmpty || !config.apiHash.isEmpty

            if decodedHasCredentials || !nativeHasCredentials {
                config = decodedConfig
            } else {
                await self.saveConfig(config)
            }
        }

        if let favs = res["favorites"] as? [String] {
            favorites.formUnion(favs)
        }

        await MediaCacheManager.shared.flushPendingWrites()
        if let rawPhotos = res["photos"] {
            let parsed = decodePhotos(from: rawPhotos)
            if !parsed.isEmpty {
                photos = parsed
                mediaRevision += 1
            }
        }

        updateCacheStats(from: res["cacheStats"])
        persistNativeMetadata()
    }

    private func decodePhotos(from raw: Any) -> [PhotoItem] {
        guard let data = try? JSONSerialization.data(withJSONObject: raw),
              let items = try? JSONDecoder().decode([PhotoItem].self, from: data) else {
            return []
        }
        return items.sorted { $0.timestamp > $1.timestamp }
    }

    private func updateCacheStats(from raw: Any?) {
        if let dict = raw as? [String: Any],
           let count = dict["count"] as? Int,
           let sizeMB = dict["sizeMB"] as? String {
            cacheStats = CacheStats(count: count, sizeMB: sizeMB)
        } else {
            cacheStats = MediaCacheManager.shared.diskCacheStats()
        }
    }

    private func persistNativeMetadata() {
        MediaCacheManager.shared.saveMetadata(photos: photos, favorites: favorites, config: config)
    }
}
