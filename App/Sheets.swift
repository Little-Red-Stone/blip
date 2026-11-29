import SwiftUI

// MARK: - 绑定弹窗 (从已装应用发起: 先搜站再绑定)

@MainActor
final class BindVM: ObservableObject {
    @Published var query = ""
    @Published var groups: [SearchGroup] = []
    @Published var searching = false
    @Published var searched = false
}

struct BindSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let app: AppInfo
    @StateObject private var vm = BindVM()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("追踪 · \(app.name)").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            HStack {
                TextField("在更新源搜索…", text: $vm.query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(go)
                Button("搜索") { go() }.disabled(vm.searching)
            }
            if vm.searching {
                HStack { ProgressView(); Text("正在并发搜索…").foregroundColor(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else if !vm.searched {
                Text("搜索后从结果中选一条绑定, 会记录出处站点与破解人")
                    .font(.caption).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(vm.groups) { g in
                            BindGroup(g: g, app: app, onDone: { dismiss() })
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 720, height: 520)
        .onAppear { vm.query = BindHelpers.cleanQuery(app.name) }
    }

    private func go() {
        let q = vm.query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        vm.searching = true
        vm.searched = true
        Task {
            do {
                struct Wrapper: Codable { let sites: [SearchGroup] }
                let w: Wrapper = try await API.shared.request(
                    "/api/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q)")
                await MainActor.run { vm.groups = w.sites }
            } catch {
                state.showToast(error.localizedDescription, isError: true)
            }
            vm.searching = false
        }
    }
}

struct BindGroup: View {
    @EnvironmentObject var state: AppState
    let g: SearchGroup
    let app: AppInfo
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SiteTag(name: g.siteName, colorHex: g.siteColor)
                Spacer()
                if !g.ok {
                    Text("⚠ \(g.error ?? "失败")").font(.caption).foregroundColor(.red)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            ForEach(g.results.prefix(6)) { r in
                Divider().padding(.leading, 12)
                HStack(spacing: 10) {
                    AppIconView(icon: r.icon, name: r.name, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.name).font(.system(size: 13)).fontWeight(.medium)
                        HStack(spacing: 10) {
                            if let v = r.version, !v.isEmpty {
                                Text("v\(v)").font(.caption).monospaced().foregroundColor(.accentColor)
                            }
                            if let c = r.cracker, !c.isEmpty {
                                Text("破解: \(c)").font(.caption).foregroundColor(.secondary)
                            }
                            if let d = r.date, !d.isEmpty {
                                Text(d).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button("绑定") { Task { await bind(r) } }
                        .controlSize(.small).buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private func bind(_ r: SearchResult) async {
        do {
            let resp: OKResponse = try await API.shared.request("/api/watchlist/add", body: [
                "name": app.name, "path": app.path, "bundle_id": app.bundleId ?? "",
                "version": app.version ?? "",
                "site_id": r.site, "site_name": r.name, "site_url": r.url,
                "cracker": r.cracker ?? "",
            ])
            _ = resp
            await state.refreshWatch()
            await state.refreshApps()
            state.showToast("已绑定「\(r.name)」")
            onDone()
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }
}

// MARK: - 绑定弹窗 (从搜索结果发起: 选本机应用)

@MainActor
final class BindToAppVM: ObservableObject {
    @Published var apps: [AppInfo] = []
    @Published var filter = ""
}

struct BindToAppSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let siteInfo: SearchResult
    @StateObject private var vm = BindToAppVM()

    private var filtered: [AppInfo] {
        let list = vm.apps.sorted {
            BindHelpers.quickScore($0.name, siteInfo.name) > BindHelpers.quickScore($1.name, siteInfo.name)
        }
        guard vm.filter.isEmpty else {
            return list.filter { $0.name.lowercased().contains(vm.filter.lowercased()) }
        }
        return Array(list.prefix(12))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("绑定到本机应用 · \(siteInfo.name)").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            TextField("过滤…", text: $vm.filter).textFieldStyle(.roundedBorder)
            List(filtered) { a in
                HStack {
                    AppIconView(icon: a.icon, name: a.name, size: 26)
                    Text(a.name).fontWeight(.medium)
                    Text(a.version ?? "").font(.caption).monospaced().foregroundColor(.secondary)
                    Spacer()
                    Button("绑定") { Task { await bind(a) } }.controlSize(.small)
                }
            }
            .frame(height: 300)
        }
        .padding(18)
        .frame(width: 560)
        .task {
            struct Wrapper: Codable { let apps: [AppInfo] }
            if let w: Wrapper = try? await API.shared.request("/api/apps") {
                await MainActor.run { vm.apps = w.apps }
            }
        }
    }

    private func bind(_ app: AppInfo) async {
        do {
            let r: OKResponse = try await API.shared.request("/api/watchlist/add", body: [
                "name": app.name, "path": app.path, "bundle_id": app.bundleId ?? "",
                "version": app.version ?? "",
                "site_id": siteInfo.site, "site_name": siteInfo.name,
                "site_url": siteInfo.url, "cracker": siteInfo.cracker ?? "",
            ])
            await state.refreshWatch()
            await state.refreshApps()
            state.showToast("已追踪 \(app.name) ← \(siteInfo.name)")
            dismiss()
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }
}

// MARK: - 详情弹窗

@MainActor
final class DetailVM: ObservableObject {
    @Published var detail: DetailInfo?
    @Published var error: String?
}

struct DetailSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let result: SearchResult
    @StateObject private var vm = DetailVM()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("详情 · \(result.name)").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            if let d = vm.detail {
                HStack(spacing: 14) {
                    if let v = d.version, !v.isEmpty {
                        Text("版本 v\(v)").monospaced()
                    }
                    if let c = d.cracker, !c.isEmpty {
                        Text("破解: \(c)")
                    }
                    if let dt = d.date, !dt.isEmpty {
                        Text(dt).foregroundColor(.secondary)
                    }
                    ForEach(Array((d.extra ?? [:]).sorted(by: { $0.key < $1.key })), id: \.key) { k, v in
                        Text("\(k): \(v)").foregroundColor(.secondary)
                    }
                }
                .font(.system(size: 12))
                Divider()
                if let dls = d.downloads, !dls.isEmpty {
                    List(dls) { dl in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dl.name?.isEmpty == false ? dl.name! : (dl.host ?? ""))
                                    .font(.system(size: 12)).lineLimit(1)
                                Text(dl.url).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer()
                            let direct = dl.direct ?? false
                            Text(direct ? "可推送" : "需浏览器")
                                .font(.caption).foregroundColor(direct ? .green : .secondary)
                            Button(direct ? "推送" : "打开") {
                                Task { await send(dl) }
                            }
                            .controlSize(.small)
                        }
                    }
                    .frame(maxHeight: 240)
                } else {
                    Text("该页面未解析到直链 (需登录/广告短链), 点下方按钮在浏览器打开")
                        .font(.caption).foregroundColor(.secondary)
                }
                HStack {
                    Spacer()
                    Button("打开出处页") { Task { await openPage() } }
                    Button("下载") { Task { await download() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if let error = vm.error {
                Text("获取失败: \(error)").foregroundColor(.red)
            } else {
                HStack { ProgressView(); Text("正在获取…").foregroundColor(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
        }
        .padding(18)
        .frame(width: 680, height: 420)
        .task { await load() }
    }

    private func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    private func load() async {
        do {
            struct Wrapper: Codable { let detail: DetailInfo }
            let w: Wrapper = try await API.shared.request(
                "/api/detail?site=\(result.site)&url=\(enc(result.url))")
            vm.detail = w.detail
        } catch {
            vm.error = error.localizedDescription
        }
    }

    private func send(_ dl: DownloadLink) async {
        do {
            let r: DownloadResponse = try await API.shared.request("/api/download", body: [
                "site_id": result.site, "site_url": result.url,
                "link": dl.url, "app_name": result.name,
            ])
            state.showToast(r.message ?? "已处理", isError: r.mode == "failed")
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }

    private func openPage() async {
        do {
            let r: DownloadResponse = try await API.shared.request("/api/open_page", body: [
                "site_id": result.site, "site_url": result.url, "app_name": result.name,
            ])
            state.showToast(r.message ?? "已打开")
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }

    private func download() async {
        do {
            let r: DownloadResponse = try await API.shared.request("/api/download", body: [
                "site_id": result.site, "site_url": result.url, "app_name": result.name,
                "version": result.version ?? "", "cracker": result.cracker ?? "",
            ])
            state.showToast(r.message ?? "已处理", isError: r.mode == "failed")
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }
}

// MARK: - 版本历史弹窗

@MainActor
final class HistorySheetVM: ObservableObject {
    @Published var items: [VersionHistoryItem] = []
}

struct HistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let watchId: Int
    let appName: String
    @StateObject private var vm = HistorySheetVM()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("版本历史 · \(appName)").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            if vm.items.isEmpty {
                Text("暂无记录").foregroundColor(.secondary).frame(minHeight: 100)
            } else {
                List(vm.items) { h in
                    HStack {
                        Text("v\(h.version)").monospaced().foregroundColor(.accentColor)
                        if let c = h.cracker, !c.isEmpty {
                            Text("破解: \(c)").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(h.seenAt ?? "").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 520, height: 380)
        .task {
            struct Wrapper: Codable { let version_history: [VersionHistoryItem] }
            if let w: Wrapper = try? await API.shared.request("/api/vhistory?id=\(watchId)") {
                vm.items = w.version_history
            }
        }
    }
}

// MARK: - 设置弹窗

@MainActor
final class SettingsVM: ObservableObject {
    @Published var residentInstalled = false
    @Published var dailyInstalled = false
    @Published var notify = true
    @Published var hour = 10
    @Published var rb: RayburstStatus?
    @Published var loaded = false
    @Published var sources: [SourceInfo] = []
    @Published var showAddYaml = false
    @Published var showWizard = false
    @Published var aria2Port = ""
    @Published var aria2Secret = ""
    @Published var aria2Dir = ""
    @Published var aiProvider = "api"
    @Published var aiBaseUrl = "https://api.openai.com/v1"
    @Published var aiModel = "gpt-4o-mini"
    @Published var aiKey = ""
}

struct SettingsSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsVM()


    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("设置").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            if !vm.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            } else {
                Form {
                    Section("后台") {
                        Toggle("开机自启动 (常驻状态栏)", isOn: Binding(
                            get: { vm.residentInstalled },
                            set: { on in Task { await setResident(on) } }))
                        Toggle("发现更新弹系统通知", isOn: Binding(
                            get: { vm.notify },
                            set: { on in
                                vm.notify = on
                                Task { await saveSetting("notify", on ? "1" : "0") }
                            }))
                        HStack {
                            Text("每日定时检查")
                            Picker("", selection: Binding(
                                get: { vm.hour },
                                set: { h in
                                    vm.hour = h
                                    Task { await setDaily(hour: h) }
                                })) {
                                ForEach(0..<24, id: \.self) { h in
                                    Text(String(format: "%02d:00", h)).tag(h)
                                }
                            }
                            .frame(width: 110)
                        }
                    }
                    Section("更新源") {
                        SourcesSection(showAddYaml: $vm.showAddYaml,
                                       showWizard: $vm.showWizard,
                                       onDelete: { sid in Task { await deleteSource(sid) } })
                    }
                    Section("AI 向导") {
                        Picker("服务", selection: Binding(
                            get: { vm.aiProvider },
                            set: { p in
                                vm.aiProvider = p
                                Task { await saveSetting("ai_provider", p) }
                            })) {
                            Text("OpenAI 兼容 API").tag("api")
                            Text("opencode CLI").tag("opencode")
                        }
                        if vm.aiProvider == "api" {
                            TextField("API 地址 (如 https://api.openai.com/v1)", text: Binding(
                                get: { vm.aiBaseUrl },
                                set: { v in
                                    vm.aiBaseUrl = v
                                    Task { await saveSetting("ai_base_url", v) }
                                }))
                            TextField("模型 (如 gpt-4o-mini)", text: Binding(
                                get: { vm.aiModel },
                                set: { v in
                                    vm.aiModel = v
                                    Task { await saveSetting("ai_model", v) }
                                }))
                            SecureField("API Key", text: Binding(
                                get: { vm.aiKey },
                                set: { v in
                                    vm.aiKey = v
                                    Task { await saveSetting("ai_key", v) }
                                }))
                        }
                        Text("「AI 添加源」向导将调用此 API 分析站点并生成适配器。Key 仅保存在本机。")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    Section("Rayburst / aria2") {
                        HStack {
                            Text("状态")
                            Spacer()
                            Text(vm.rb?.running == true ? "已连接" : "未连接")
                                .foregroundColor(vm.rb?.running == true ? .green : .secondary)
                        }
                        TextField("RPC 端口 (留空自动读取)", text: Binding(
                            get: { vm.aria2Port },
                            set: { v in
                                vm.aria2Port = v
                                Task { await saveSetting("aria2_port", v) }
                            }))
                        SecureField("RPC 密钥 (留空自动读取)", text: Binding(
                            get: { vm.aria2Secret },
                            set: { v in
                                vm.aria2Secret = v
                                Task { await saveSetting("aria2_secret", v) }
                            }))
                        TextField("下载目录 (留空自动读取)", text: Binding(
                            get: { vm.aria2Dir },
                            set: { v in
                                vm.aria2Dir = v
                                Task { await saveSetting("aria2_dir", v) }
                            }))
                        Button("清除手动配置 (恢复自动读取)") {
                            vm.aria2Port = ""; vm.aria2Secret = ""; vm.aria2Dir = ""
                            Task {
                                await saveSetting("aria2_port", "")
                                await saveSetting("aria2_secret", "")
                                await saveSetting("aria2_dir", "")
                            }
                        }
                        .font(.caption)
                    }
                    Section("其他") {
                        Button("导出下载记录 JSON") { Task { await export() } }
                        HStack {
                            Text("Python 后端目录")
                            Spacer()
                            Text(API.projectDir().path)
                                .font(.caption).foregroundColor(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .padding(14)
        .frame(width: 540, height: 680)
        .task { await load() }
        .sheet(isPresented: $vm.showAddYaml) {
            AddYamlSheet { Task { await loadSources() } }
        }
        .sheet(isPresented: $vm.showWizard) {
            SourceWizardSheet { Task { await loadSources() } }
        }
    }

    private func loadSources() async {
        struct W: Codable { let sources: [SourceInfo] }
        if let w: W = try? await API.shared.request("/api/sources") {
            vm.sources = w.sources
        }
    }

    private func deleteSource(_ sid: String) async {
        let r: OKResponse = (try? await API.shared.request("/api/sources/delete", body: ["id": sid])) ?? OKResponse(ok: nil)
        _ = r
        await loadSources()
        state.showToast("已删除源 \(sid)")
    }

    private func load() async {
        struct SW: Codable { let settings: SettingsData }
        struct LS: Codable { let installed: Bool }
        if let sw: SW = try? await API.shared.request("/api/settings") {
            state.settings = sw.settings
            vm.hour = Int(sw.settings.checkHour) ?? 10
            vm.notify = sw.settings.notify == "1"
            vm.aiProvider = (sw.settings.aiProvider?.isEmpty == false) ? sw.settings.aiProvider! : "api"
            vm.aiBaseUrl = sw.settings.aiBaseUrl ?? "https://api.openai.com/v1"
            vm.aiModel = sw.settings.aiModel ?? "gpt-4o-mini"
            vm.aiKey = sw.settings.aiKey ?? ""
        }
        if let r: LS = try? await API.shared.request("/api/launchd/menubar/status") {
            vm.residentInstalled = r.installed
        }
        if let r: LS = try? await API.shared.request("/api/launchd/status") {
            vm.dailyInstalled = r.installed
        }
        struct RBW: Codable {
            struct Conf: Codable { let port: Int; let dir: String? }
            let conf: Conf?
            let overrides: Overrides?
            struct Overrides: Codable { let aria2Port: String?; let aria2Secret: String?; let aria2Dir: String? }
        }
        if let r: RBW = try? await API.shared.request("/api/rayburst") {
            vm.rb = RayburstStatus(conf: r.conf.map { .init(port: $0.port, dir: $0.dir) }, running: true)
            vm.aria2Port = r.overrides?.aria2Port ?? ""
            vm.aria2Secret = r.overrides?.aria2Secret ?? ""
            vm.aria2Dir = r.overrides?.aria2Dir ?? ""
        }
        await loadSources()
        vm.loaded = true
    }

    private func setResident(_ on: Bool) async {
        struct R: Codable { let ok: Bool }
        let path = on ? "/api/launchd/menubar/install" : "/api/launchd/menubar/remove"
        do {
            let r: R = try await API.shared.request(path, body: ["hour": vm.hour])
            vm.residentInstalled = on && r.ok
            state.showToast(r.ok ? (on ? "已设置开机自启" : "已移除自启") : "操作失败", isError: !r.ok)
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }

    private func setDaily(hour h: Int) async {
        struct R: Codable { let ok: Bool }
        do {
            let r: R = try await API.shared.request("/api/launchd/install", body: ["hour": h])
            state.showToast(r.ok ? "已更新定时检查 (\(String(format: "%02d", h)):00)" : "操作失败", isError: !r.ok)
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }

    private func saveSetting(_ key: String, _ value: String) async {
        _ = try? await API.shared.request("/api/settings", body: [key: value]) as OKResponse
    }

    private func saveEnabled() async {
        let json = (try? JSONEncoder().encode(state.enabledSites))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        _ = try? await API.shared.request("/api/settings", body: ["enabled_sites": json]) as OKResponse
    }

    private func export() async {
        struct R: Codable { let path: String }
        if let r: R = try? await API.shared.request("/api/export") {
            state.showToast("已导出: \(r.path)")
        }
    }
}

// MARK: - 工具

enum BindHelpers {
    static func cleanQuery(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(
            of: #"\s*v?\d+(\.\d+)*.*$"#, with: "", options: .regularExpression)
        return cleaned.isEmpty ? name : cleaned
    }

    static func quickScore(_ appName: String, _ siteName: String) -> Double {
        func norm(_ s: String) -> Set<String> {
            let cleaned = s.lowercased()
                .replacingOccurrences(of: #"\d+"#, with: " ", options: .regularExpression)
            return Set(cleaned.split(separator: " ").map(String.init))
        }
        let a = norm(appName), b = norm(siteName)
        let inter = a.intersection(b).count
        return Double(inter) / Double(max(1, min(a.count, b.count)))
    }
}
