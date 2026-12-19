import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case library
    case memories
    case albums
    case search
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "Thư viện"
        case .memories: return "Kỷ niệm"
        case .albums: return "Album"
        case .search: return "Tìm kiếm"
        case .settings: return "Cài đặt"
        }
    }

    var symbolName: String {
        switch self {
        case .library: return "photo.on.rectangle.angled"
        case .memories: return "sparkles"
        case .albums: return "rectangle.stack"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape"
        }
    }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case video = "Video"
    case today = "Hôm nay"
    case thisWeek = "Tuần này"
    case favorites = "Yêu thích"
    case album = "Album"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .all: return "photo.on.rectangle"
        case .video: return "video"
        case .today: return "sun.max"
        case .thisWeek: return "calendar"
        case .favorites: return "heart"
        case .album: return "square.stack.3d.up"
        }
    }
}

struct PhotoItem: Identifiable, Codable, Hashable {
    let id: String
    let messageId: Int
    var remoteUrl: String?
    var remoteThumbnailUrl: String?
    var author: String?
    var caption: String?
    var originalUrl: String?
    var groupedId: String?
    var timestamp: Double
    var isCarousel: Bool
    var mediaType: String
    var duration: Int?
    var platform: String

    var date: Date {
        Date(timeIntervalSince1970: timestamp / 1000.0)
    }

    var isVideo: Bool {
        mediaType == "video"
    }

    var isTwitter: Bool {
        platform == "twitter"
    }

    var platformDisplayName: String {
        isTwitter ? "Twitter (X)" : "Instagram"
    }

    var formattedDuration: String {
        let total = max(duration ?? 0, 0)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct DateGroup: Identifiable {
    var id: String { dateTitle }
    let dateTitle: String
    let photos: [PhotoItem]
}

struct PostAlbum: Identifiable, Hashable {
    let id: String
    let title: String
    let originalUrl: String?
    let author: String
    let date: Date
    let coverPhoto: PhotoItem
    let photos: [PhotoItem]
}

struct FeaturedCreator: Identifiable {
    var id: String { author }
    let author: String
    let count: Int
    let coverPhoto: PhotoItem
}

struct TelegramConfig: Codable, Equatable {
    var apiId: String
    var apiHash: String
    var botToken: String
    var channelId: String
    var phoneNumber: String?
    var sessionString: String?
    var isLoggedIn: Bool

    static let defaultConfig = TelegramConfig(
        apiId: "",
        apiHash: "",
        botToken: "9259768287:AAHtvb_axOPOWrbHznw1tdok92gHjLqxY-U",
        channelId: "-1004288667686",
        phoneNumber: "",
        sessionString: "",
        isLoggedIn: false
    )

    func toDictionary() -> [String: Any] {
        [
            "apiId": apiId,
            "apiHash": apiHash,
            "botToken": botToken,
            "channelId": channelId,
            "phoneNumber": phoneNumber ?? "",
            "sessionString": sessionString ?? "",
            "isLoggedIn": isLoggedIn,
        ]
    }
}

struct CacheStats: Equatable {
    var count: Int
    var sizeMB: String
}

struct ViewerContext: Identifiable {
    let id = UUID()
    let photos: [PhotoItem]
    let initialPhotoId: String
}

struct SlideshowContext: Identifiable {
    let id = UUID()
    let title: String
    let photos: [PhotoItem]
}

enum SlideshowSpeed: Double, CaseIterable, Identifiable {
    case fast = 2
    case normal = 3
    case medium = 5
    case slow = 8
    case relaxed = 12

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .fast: return "2 giây"
        case .normal: return "3 giây"
        case .medium: return "5 giây"
        case .slow: return "8 giây"
        case .relaxed: return "12 giây"
        }
    }
}

struct BackupPayload: Codable {
    let app: String
    let version: String
    let exportedAt: String
    let config: TelegramConfig
}
