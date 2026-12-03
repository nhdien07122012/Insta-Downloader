import Foundation
import Photos
import UIKit

final class MediaCacheManager: @unchecked Sendable {
    static let shared = MediaCacheManager()

    private let fileManager = FileManager.default
    private let ioQueue = DispatchQueue(label: "com.instaphotos.mediacache", qos: .userInitiated)
    private let thumbCache = NSCache<NSString, UIImage>()
    private let hdCache = NSCache<NSString, UIImage>()
    private var openHandles: [String: FileHandle] = [:]

    private let thumbsDir: URL
    private let hdDir: URL
    private let metadataURL: URL

    struct PersistedMetadata: Codable {
        var photos: [PhotoItem]
        var favorites: [String]
        var config: TelegramConfig?
    }

    private init() {
        let cachesBase = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let mediaRoot = cachesBase.appendingPathComponent("InstaPhotosMedia", isDirectory: true)
        thumbsDir = mediaRoot.appendingPathComponent("thumbs", isDirectory: true)
        hdDir = mediaRoot.appendingPathComponent("hd", isDirectory: true)

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? cachesBase
        let metaDir = appSupport.appendingPathComponent("InstaPhotos", isDirectory: true)
        metadataURL = metaDir.appendingPathComponent("metadata.json")

        try? fileManager.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: hdDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: metaDir, withIntermediateDirectories: true)

        thumbCache.countLimit = 400
        hdCache.countLimit = 40
    }

    func thumbURL(for messageId: Int) -> URL {
        thumbsDir.appendingPathComponent("\(messageId).jpg")
    }

    func hdURL(for messageId: Int, ext: String) -> URL {
        hdDir.appendingPathComponent("\(messageId).\(ext)")
    }

    func existingHDURL(for messageId: Int, isVideo: Bool) -> URL? {
        let ext = isVideo ? "mp4" : "jpg"
        let url = hdURL(for: messageId, ext: ext)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func existingThumbMessageIds() -> [Int] {
        ioQueue.sync {
            guard let files = try? fileManager.contentsOfDirectory(at: thumbsDir, includingPropertiesForKeys: nil) else {
                return []
            }
            return files.compactMap { url in
                Int(url.deletingPathExtension().lastPathComponent)
            }
        }
    }

    private func targetURL(kind: String, messageId: Int, ext: String) -> URL {
        kind == "hd" ? hdURL(for: messageId, ext: ext) : thumbURL(for: messageId)
    }

    func saveBase64Media(kind: String, messageId: Int, ext: String, base64: String) {
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return }
        let dest = targetURL(kind: kind, messageId: messageId, ext: ext)
        ioQueue.async {
            try? data.write(to: dest, options: .atomic)
        }
    }

    func startChunkedWrite(kind: String, messageId: Int, ext: String) {
        let dest = targetURL(kind: kind, messageId: messageId, ext: ext)
        let tempDest = dest.appendingPathExtension("part")
        let key = "\(kind)_\(messageId)_\(ext)"
        ioQueue.async {
            if let existing = self.openHandles.removeValue(forKey: key) {
                try? existing.close()
            }
            try? self.fileManager.removeItem(at: tempDest)
            self.fileManager.createFile(atPath: tempDest.path, contents: nil)
            if let handle = try? FileHandle(forWritingTo: tempDest) {
                self.openHandles[key] = handle
            }
        }
    }

    func appendChunk(kind: String, messageId: Int, ext: String, base64: String) {
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return }
        let key = "\(kind)_\(messageId)_\(ext)"
        ioQueue.async {
            if let handle = self.openHandles[key] {
                try? handle.write(contentsOf: data)
            }
        }
    }

    func finishChunkedWrite(kind: String, messageId: Int, ext: String) {
        let dest = targetURL(kind: kind, messageId: messageId, ext: ext)
        let tempDest = dest.appendingPathExtension("part")
        let key = "\(kind)_\(messageId)_\(ext)"
        ioQueue.async {
            if let handle = self.openHandles.removeValue(forKey: key) {
                try? handle.close()
            }
            if self.fileManager.fileExists(atPath: tempDest.path) {
                try? self.fileManager.removeItem(at: dest)
                try? self.fileManager.moveItem(at: tempDest, to: dest)
            }
        }
    }

    func flushPendingWrites() async {
        await withCheckedContinuation { continuation in
            ioQueue.async {
                continuation.resume()
            }
        }
    }

    func cachedThumbImage(for messageId: Int) -> UIImage? {
        let key = NSString(string: "t_\(messageId)")
        if let mem = thumbCache.object(forKey: key) {
            return mem
        }
        let disk = thumbURL(for: messageId)
        if fileManager.fileExists(atPath: disk.path),
           let image = UIImage(contentsOfFile: disk.path) {
            thumbCache.setObject(image, forKey: key)
            return image
        }
        return nil
    }

    func cachedHDImage(for messageId: Int) -> UIImage? {
        let key = NSString(string: "h_\(messageId)")
        if let mem = hdCache.object(forKey: key) {
            return mem
        }
        let disk = hdURL(for: messageId, ext: "jpg")
        if fileManager.fileExists(atPath: disk.path),
           let image = UIImage(contentsOfFile: disk.path) {
            hdCache.setObject(image, forKey: key)
            return image
        }
        return nil
    }

    func loadThumbnail(for photo: PhotoItem) async -> UIImage? {
        if let cached = cachedThumbImage(for: photo.messageId) {
            return cached
        }
        let remoteStr = photo.remoteThumbnailUrl ?? photo.remoteUrl
        guard let remoteStr, let url = URL(string: remoteStr) else {
            return nil
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let image = UIImage(data: data) {
                let dest = thumbURL(for: photo.messageId)
                ioQueue.async {
                    try? data.write(to: dest, options: .atomic)
                }
                thumbCache.setObject(image, forKey: NSString(string: "t_\(photo.messageId)"))
                return image
            }
        } catch {
            return nil
        }
        return nil
    }

    func loadHDImage(for photo: PhotoItem) async -> UIImage? {
        if let cached = cachedHDImage(for: photo.messageId) {
            return cached
        }
        guard !photo.isVideo,
              let remoteStr = photo.remoteUrl,
              let url = URL(string: remoteStr) else {
            return nil
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let image = UIImage(data: data) {
                let dest = hdURL(for: photo.messageId, ext: "jpg")
                ioQueue.async {
                    try? data.write(to: dest, options: .atomic)
                }
                hdCache.setObject(image, forKey: NSString(string: "h_\(photo.messageId)"))
                return image
            }
        } catch {
            return nil
        }
        return nil
    }

    func removeMedia(messageIds: [Int]) {
        ioQueue.async {
            for id in messageIds {
                self.thumbCache.removeObject(forKey: NSString(string: "t_\(id)"))
                self.hdCache.removeObject(forKey: NSString(string: "h_\(id)"))
                try? self.fileManager.removeItem(at: self.thumbURL(for: id))
                try? self.fileManager.removeItem(at: self.hdURL(for: id, ext: "jpg"))
                try? self.fileManager.removeItem(at: self.hdURL(for: id, ext: "mp4"))
            }
        }
    }

    func clearAllDiskCache() {
        ioQueue.sync {
            thumbCache.removeAllObjects()
            hdCache.removeAllObjects()
            try? fileManager.removeItem(at: thumbsDir)
            try? fileManager.removeItem(at: hdDir)
            try? fileManager.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
            try? fileManager.createDirectory(at: hdDir, withIntermediateDirectories: true)
        }
    }

    func diskCacheStats() -> CacheStats {
        ioQueue.sync {
            var count = 0
            var totalBytes: Int64 = 0

            if let thumbFiles = try? fileManager.contentsOfDirectory(
                at: thumbsDir,
                includingPropertiesForKeys: [.fileSizeKey]
            ) {
                count = thumbFiles.count
                for url in thumbFiles {
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    totalBytes += Int64(size)
                }
            }

            if let hdFiles = try? fileManager.contentsOfDirectory(
                at: hdDir,
                includingPropertiesForKeys: [.fileSizeKey]
            ) {
                for url in hdFiles {
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    totalBytes += Int64(size)
                }
            }

            let mb = Double(totalBytes) / (1024.0 * 1024.0)
            return CacheStats(count: count, sizeMB: String(format: "%.1f", mb))
        }
    }

    func saveMetadata(photos: [PhotoItem], favorites: Set<String>, config: TelegramConfig) {
        let payload = PersistedMetadata(
            photos: photos,
            favorites: Array(favorites),
            config: config
        )
        ioQueue.async {
            if let data = try? JSONEncoder().encode(payload) {
                try? data.write(to: self.metadataURL, options: .atomic)
            }
        }
    }

    func loadMetadata() -> (photos: [PhotoItem], favorites: Set<String>, config: TelegramConfig?) {
        ioQueue.sync {
            guard let data = try? Data(contentsOf: metadataURL),
                  let decoded = try? JSONDecoder().decode(PersistedMetadata.self, from: data) else {
                return ([], [], nil)
            }
            return (decoded.photos, Set(decoded.favorites), decoded.config)
        }
    }

    func saveToPhotoLibrary(imageURL: URL?, image: UIImage?, videoURL: URL?) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(
                domain: "InstaPhotos",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "Ứng dụng chưa được cấp quyền lưu vào Thư viện Ảnh."]
            )
        }

        try await PHPhotoLibrary.shared().performChanges {
            if let videoURL {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)
            } else if let imageURL {
                PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: imageURL)
            } else if let image {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }
}
