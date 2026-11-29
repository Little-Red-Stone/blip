import Foundation

// MARK: - 数据模型 (对应 Python API, snake_case 自动转换)

struct Site: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let color: String
    var enabled: Bool?
    var type: String?
    var searchUrl: String?
}

struct WatchItem: Codable, Identifiable {
    let id: Int
    let appName: String
    let appPath: String?
    let installedVersion: String?
    let siteId: String?
    let siteName: String?
    let siteUrl: String?
    let cracker: String?
    let lastVersion: String?
    let lastChecked: String?
    let status: String
    let error: String?
    let groupMatch: String?
    let groupNote: String?
    var icon: String?
}

struct AppInfo: Codable, Identifiable {
    let name: String
    let bundleId: String?
    let version: String?
    let path: String
    var icon: String?
    var watch: WatchItem?
    var id: String { path }
}

struct SearchResult: Codable, Identifiable {
    let name: String
    let version: String?
    let url: String
    let date: String?
    let cracker: String?
    let icon: String?
    let size: String?
    let compat: String?
    let mac: Bool?
    let site: String
    let siteName: String?
    let siteColor: String?
    var id: String { site + "|" + url }
}

struct SearchGroup: Codable, Identifiable {
    let site: String
    let siteName: String
    let siteColor: String
    let ok: Bool
    let error: String?
    let results: [SearchResult]
    var id: String { site }
}

struct DownloadLink: Codable, Identifiable {
    let host: String?
    let url: String
    let name: String?
    let direct: Bool?
    var id: String { url }
}

struct DetailInfo: Codable {
    let site: String
    let url: String
    let version: String?
    let cracker: String?
    let date: String?
    let downloads: [DownloadLink]?
    let extra: [String: String]?
}

struct HistoryItem: Codable, Identifiable {
    let id: Int
    let appName: String?
    let version: String?
    let siteId: String?
    let siteUrl: String?
    let cracker: String?
    let kind: String?
    let status: String?
    let detail: String?
    let createdAt: String?
}

struct RayburstTask: Codable, Identifiable {
    let gid: String
    let name: String?
    let state: String
    let progress: Double
    let speed: Int?
    var id: String { gid }
}

struct RayburstStatus: Codable {
    struct Conf: Codable { let port: Int; let dir: String? }
    let conf: Conf?
    let running: Bool
}

struct SettingsData: Codable {
    let checkHour: String
    let notify: String
    let enabledSites: String
    let launchdInstalled: String
    let aiProvider: String?
    let aiBaseUrl: String?
    let aiModel: String?
    let aiKey: String?

    var enabledSiteIds: [String] {
        guard let data = enabledSites.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }
}

struct LaunchdStatus: Codable { let installed: Bool }

struct CheckResult: Codable {
    struct UpdateInfo: Codable {
        let id: Int
        let appName: String
        let installedVersion: String?
        let lastVersion: String?
    }
    let results: [ResultRow]?
    let updates: [UpdateInfo]?
    struct ResultRow: Codable { let id: Int; let appName: String?; let status: String? }
}

struct DownloadResponse: Codable {
    let mode: String
    let link: String?
    let message: String?
}

struct VersionHistoryItem: Codable, Identifiable {
    let id: Int
    let version: String
    let cracker: String?
    let seenAt: String?
}

struct OKResponse: Codable {
    let ok: Bool?
}
