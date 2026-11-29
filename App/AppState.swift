import SwiftUI

// MARK: - 全局状态

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var connected = false
    @Published var sites: [Site] = []
    @Published var apps: [AppInfo] = []
    @Published var watch: [WatchItem] = []
    @Published var updateCount = 0
    @Published var checking = false
    @Published var toast: ToastMessage?
    @Published var enabledSites: [String] = []
    @Published var settings: SettingsData?

    struct ToastMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let isError: Bool
    }

    private var badgeTimer: Task<Void, Never>?

    var api: API { API.shared }

    func showToast(_ text: String, isError: Bool = false) {
        withAnimation(.easeOut(duration: 0.18)) {
            toast = ToastMessage(text: text, isError: isError)
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            await MainActor.run { [weak self] in
                if self?.toast?.text == text { self?.toast = nil }
            }
        }
    }

    // MARK: 启动

    func bootstrap() async {
        startBadgeTimer()
        await ensureAndRefresh()
        // 启动时静默检查一次
        await checkAll(silent: true)
    }

    func ensureAndRefresh() async {
        await api.ensureDaemon()
        await refreshMeta()
        await refreshWatch()
        await refreshApps()
    }

    func startBadgeTimer() {
        guard badgeTimer == nil else { return }
        badgeTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await MainActor.run { [weak self] in
                    Task { await self?.refreshBadgeOnly() }
                }
            }
        }
    }

    func refreshBadgeOnly() async {
        struct Wrapper: Codable { let items: [WatchItem] }
        guard let w: Wrapper = try? await api.request("/api/watchlist") else { return }
        watch = w.items
        updateCount = w.items.filter { $0.status == "update" }.count
    }

    func refreshMeta() async {
        struct Wrapper: Codable { let sites: [Site] }
        guard let s: Wrapper = try? await api.request("/api/sites") else { return }
        sites = s.sites
        connected = true
        struct SW: Codable { let settings: SettingsData }
        if let sw: SW = try? await api.request("/api/settings") {
            settings = sw.settings
            let en = sw.settings.enabledSiteIds.filter { id in s.sites.contains(where: { $0.id == id }) }
            enabledSites = en.isEmpty ? s.sites.map(\.id) : en
        }
    }

    func refreshWatch() async {
        struct Wrapper: Codable { let items: [WatchItem] }
        guard let w: Wrapper = try? await api.request("/api/watchlist") else { return }
        watch = w.items
        updateCount = w.items.filter { $0.status == "update" }.count
    }

    func refreshApps() async {
        struct Wrapper: Codable { let apps: [AppInfo] }
        if let w: Wrapper = try? await api.request("/api/apps") { apps = w.apps }
    }

    // MARK: 检查

    func checkAll(silent: Bool = false) async {
        if checking { return }
        checking = true
        defer { checking = false }
        do {
            let r: CheckResult = try await api.request("/api/check", body: ["notify": 0])
            await refreshWatch()
            let n = r.updates?.count ?? 0
            if !silent {
                showToast(n > 0 ? "检查完成: \(n) 个应用有更新" : "检查完成: 全部最新")
            }
        } catch {
            if !silent { showToast(error.localizedDescription, isError: true) }
        }
    }

    func checkOne(_ id: Int) async {
        do {
            _ = try await api.request("/api/check", body: ["ids": [id], "notify": 0]) as CheckResult
            await refreshWatch()
            await refreshApps()
            showToast("检查完成")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: 下载 / 打开页面

    func downloadWatch(_ w: WatchItem) async {
        do {
            let r: DownloadResponse = try await api.request("/api/download", body: [
                "watch_id": w.id, "site_id": w.siteId ?? "", "site_url": w.siteUrl ?? "",
                "app_name": w.appName,
                "version": w.lastVersion ?? w.installedVersion ?? "",
                "cracker": w.cracker ?? "",
            ])
            showToast(r.message ?? (r.mode == "rayburst" ? "已推送 Rayburst" : "已在浏览器打开"),
                      isError: r.mode == "failed")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func openPage(_ w: WatchItem) async {
        do {
            let r: DownloadResponse = try await api.request("/api/open_page", body: [
                "watch_id": w.id, "site_id": w.siteId ?? "", "site_url": w.siteUrl ?? "",
                "app_name": w.appName, "version": w.lastVersion ?? "",
            ])
            showToast(r.message ?? "已打开")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func removeWatch(_ w: WatchItem) async {
        do {
            let r: OKResponse = try await api.request("/api/watchlist/remove", body: ["id": w.id])
            _ = r
            await refreshWatch()
            await refreshApps()
            showToast("已取消追踪「\(w.appName)」")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func revealInFinder(_ path: String) {
        _ = try? Process.run(["open", "-R", path], captureOutput: false)
    }
}

extension Process {
    static func run(_ cmd: [String], captureOutput: Bool = true) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd[0])
        p.arguments = Array(cmd.dropFirst())
        if captureOutput {
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
        }
        try p.run()
        return p
    }

    static func runDetached(_ cmd: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd[0])
        p.arguments = Array(cmd.dropFirst())
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
