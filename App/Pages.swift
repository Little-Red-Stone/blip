import SwiftUI

// MARK: - 已装应用页

@MainActor
final class AppsVM: ObservableObject {
    @Published var filter = ""
    @Published var addSheet: AppInfo?
    @Published var hoveredID: String?
}

struct AppsView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var vm = AppsVM()

    private var filtered: [AppInfo] {
        guard !vm.filter.isEmpty else { return state.apps }
        return state.apps.filter { $0.name.lowercased().contains(vm.filter.lowercased()) }
    }

    var body: some View {
        Group {
            if state.apps.isEmpty {
                emptyHint("⏳", "正在扫描 /Applications…")
            } else if filtered.isEmpty {
                emptyHint("tray", "没有匹配的应用")
            } else {
                list
            }
        }
        .searchable(text: $vm.filter, prompt: "过滤已装应用…")
        .sheet(item: $vm.addSheet) { app in
            BindSheet(app: app)
        }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(filtered) { app in
                    AppsCard(app: app,
                             hovered: vm.hoveredID == app.path,
                             onHover: { h in vm.hoveredID = h ? app.path : nil },
                             onCheck: { if let w = app.watch { Task { await state.checkOne(w.id) } } },
                             onDownload: { if let w = app.watch { Task { await state.downloadWatch(w) } } },
                             onAdd: { vm.addSheet = app },
                             onReveal: { Process.runDetached(["open", "-R", app.path]) })
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
    }

    private func siteName(_ id: String) -> String {
        state.sites.first(where: { $0.id == id })?.name ?? id
    }
    private func siteColor(_ id: String) -> String {
        state.sites.first(where: { $0.id == id })?.color ?? "#888888"
    }
}

struct AppsCard: View {
    @EnvironmentObject var state: AppState
    let app: AppInfo
    let hovered: Bool
    let onHover: (Bool) -> Void
    let onCheck: () -> Void
    let onDownload: () -> Void
    let onAdd: () -> Void
    let onReveal: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AppIconView(icon: app.icon, name: app.name)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(app.name).fontWeight(.semibold)
                    if let w = app.watch {
                        StatusBadge(status: w.status)
                    } else {
                        Text("未跟踪")
                            .font(.system(size: 11)).foregroundColor(.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        if let w = app.watch {
                            Button("检查", action: onCheck).help("检查这一项的更新")
                            Button("下载", action: onDownload)
                                .buttonStyle(.borderedProminent).controlSize(.small)
                                .help("下载最新版 (直链推送 Rayburst, 网盘/短链转浏览器)")
                        } else {
                            Button("＋ 追踪", action: onAdd)
                                .buttonStyle(.borderedProminent).controlSize(.small)
                                .help("绑定到资源站条目, 开始追踪更新")
                        }
                        Button(action: onReveal) { Image(systemName: "folder") }
                            .help("在 Finder 中显示")
                    }
                    .opacity(hovered ? 1 : 0.75)
                }
                FlowLayout(spacing: 6, lineSpacing: 5) {
                    MetaChip(icon: "desktopcomputer", text: "本机 \(app.version ?? "?")",
                             monospacedValue: true)
                    if let w = app.watch, let sid = w.siteId, !sid.isEmpty {
                        MetaChip(icon: "globe",
                                 text: state.sites.first(where: { $0.id == sid })?.name ?? sid)
                    }
                    if let w = app.watch, let lv = w.lastVersion, !lv.isEmpty {
                        MetaChip(icon: "arrow.down.to.line", text: "站点 v\(lv)",
                                 color: Theme.accent, monospacedValue: true)
                    }
                    if let w = app.watch, let c = w.cracker, !c.isEmpty {
                        MetaChip(icon: "puzzlepiece", text: "破解: \(c)")
                    }
                    if let w = app.watch, w.groupMatch == "diff" {
                        MetaChip(icon: "exclamationmark.triangle",
                                 text: w.groupNote ?? "新版来自不同破解组", color: Theme.update)
                    }
                    if let w = app.watch, let t = w.lastChecked, !t.isEmpty {
                        MetaChip(icon: "clock", text: "检查于 \(t)")
                    }
                }
            }
        }
        .padding(12)
        .cardStyle(hovered: hovered)
        .padding(2)
        .onHover(perform: onHover)
    }
}

// MARK: - 追踪列表页

@MainActor
final class WatchVM: ObservableObject {
    @Published var removeTarget: WatchItem?
    @Published var historyTarget: WatchItem?
    @Published var hoveredID: Int?
}

struct WatchView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var vm = WatchVM()

    var body: some View {
        Group {
            if state.watch.isEmpty {
                emptyHint("target", "还没有追踪任何应用\n到「已装应用」页点 ＋追踪, 或到「搜索下载」页绑定")
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.watch) { w in
                            WatchCard(w: w,
                                      hovered: vm.hoveredID == w.id,
                                      siteName: siteName(w.siteId),
                                      siteColor: siteColor(w.siteId),
                                      onHover: { h in vm.hoveredID = h ? w.id : nil },
                                      onCheck: { Task { await state.checkOne(w.id) } },
                                      onDownload: { Task { await state.downloadWatch(w) } },
                                      onOpen: { Task { await state.openPage(w) } },
                                      onHistory: { vm.historyTarget = w },
                                      onRemove: { vm.removeTarget = w })
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(Theme.bg)
        .task { await state.refreshWatch() }
        .sheet(item: $vm.historyTarget) { w in
            HistorySheet(watchId: w.id, appName: w.appName)
        }
        .confirmationDialog(
            "取消追踪「\(vm.removeTarget?.appName ?? "")」?",
            isPresented: Binding(get: { vm.removeTarget != nil },
                                 set: { if !$0 { vm.removeTarget = nil } }),
            titleVisibility: .visible) {
            Button("取消追踪", role: .destructive) {
                if let w = vm.removeTarget { Task { await state.removeWatch(w) } }
                vm.removeTarget = nil
            }
            Button("算了", role: .cancel) { vm.removeTarget = nil }
        } message: {
            Text("仅移出追踪列表, 不会删除应用")
        }
    }

    private func siteName(_ id: String?) -> String {
        guard let id else { return "" }
        return state.sites.first(where: { $0.id == id })?.name ?? id
    }
    private func siteColor(_ id: String?) -> String {
        guard let id else { return "#888888" }
        return state.sites.first(where: { $0.id == id })?.color ?? "#888888"
    }
}

struct WatchCard: View {
    let w: WatchItem
    let hovered: Bool
    let siteName: String
    let siteColor: String
    let onHover: (Bool) -> Void
    let onCheck: () -> Void
    let onDownload: () -> Void
    let onOpen: () -> Void
    let onHistory: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // 有更新时左侧橙色指示条
            RoundedRectangle(cornerRadius: 2)
                .fill(w.status == "update" ? Theme.update : Theme.card.opacity(0))
                .frame(width: 3)
                .padding(.vertical, 2)

            AppIconView(icon: w.icon, name: w.appName)

            VStack(alignment: .leading, spacing: 7) {
                // 第一行: 名称 + 状态徽章 + 操作按钮 (右对齐)
                HStack(spacing: 8) {
                    Text(w.appName).fontWeight(.semibold)
                    StatusBadge(status: w.status)
                    Spacer()
                    HStack(spacing: 6) {
                        Button("检查", action: onCheck).help("检查这一项的更新")
                        Button {
                            onDownload()
                        } label: {
                            Label("下载", systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .help("下载最新版 (直链推送 Rayburst, 网盘/短链转浏览器)")
                        Button(action: onOpen) { Image(systemName: "globe") }
                            .help("在浏览器打开出处页面 (不会触发下载)")
                        Button(action: onHistory) { Image(systemName: "clock.arrow.circlepath") }
                            .help("查看版本历史")
                        Button(role: .destructive, action: onRemove) { Image(systemName: "xmark") }
                            .help("取消追踪 (不影响应用本身)")
                    }
                    .opacity(hovered ? 1 : 0.72)
                }
                // 第二行: 信息 chips (自动换行, 结构固定)
                FlowLayout(spacing: 6, lineSpacing: 5) {
                    MetaChip(icon: "desktopcomputer", text: "本机 \(w.installedVersion ?? "?")",
                             monospacedValue: true)
                    if let lv = w.lastVersion, !lv.isEmpty {
                        MetaChip(icon: "arrow.down.to.line", text: "站点 v\(lv)",
                                 color: Theme.accent, monospacedValue: true)
                    }
                    if !siteName.isEmpty {
                        MetaChip(icon: "globe", text: siteName)
                    }
                    if let c = w.cracker, !c.isEmpty {
                        MetaChip(icon: "puzzlepiece", text: "破解: \(c)")
                    }
                    if w.groupMatch == "same" {
                        MetaChip(icon: "checkmark", text: "同破解组", color: Theme.ok)
                    }
                    if w.groupMatch == "diff" {
                        MetaChip(icon: "exclamationmark.triangle",
                                 text: w.groupNote ?? "新版来自不同破解组", color: Theme.update)
                    }
                    if let e = w.error, !e.isEmpty {
                        MetaChip(icon: "exclamationmark.octagon", text: e, color: Theme.danger)
                    }
                }
            }
        }
        .padding(12)
        .cardStyle(hovered: hovered)
        .padding(2)
        .onHover(perform: onHover)
    }
}

// MARK: - 搜索下载页

@MainActor
final class SearchVM: ObservableObject {
    @Published var query = ""
    @Published var groups: [SearchGroup] = []
    @Published var searching = false
    @Published var searched = false
    @Published var detailTarget: SearchResult?
    @Published var bindTarget: SearchResult?
    @Published var downloading: Set<String> = []
    @Published var hoveredID: String?
}

struct SearchView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var vm = SearchVM()

    var body: some View {
        VStack(spacing: 0) {
            // 搜索条
            HStack(spacing: 10) {
                TextField("同时搜索 \(state.sites.count) 个资源站…", text: $vm.query)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 420)
                    .onSubmit { go() }
                Button("搜索") { go() }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.query.trimmingCharacters(in: .whitespaces).isEmpty || vm.searching)
                ForEach(state.sites) { s in
                    siteChip(s)
                }
                Spacer()
            }
            .padding(14)
            Divider()
            content
        }
        .background(Theme.bg)
        .overlay(alignment: .bottom) {
            ToastOverlay(toast: state.toast)
        }
        .sheet(item: $vm.detailTarget) { r in DetailSheet(result: r) }
        .sheet(item: $vm.bindTarget) { r in BindToAppSheet(siteInfo: r) }
    }

    @ViewBuilder
    private var content: some View {
        if vm.searching {
            VStack(spacing: 12) {
                RadarSpinner()
                Text("正在并发搜索…").foregroundColor(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if vm.groups.isEmpty {
            emptyHint("magnifyingglass",
                      vm.searched ? "无结果" : "输入应用名称开始搜索\n结果支持推送 Rayburst 或跳转浏览器下载")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(vm.groups) { g in groupCard(g) }
                }.padding(16)
            }
        }
    }

    private func siteChip(_ s: Site) -> some View {
        let on = state.enabledSites.contains(s.id)
        return Button {
            if let i = state.enabledSites.firstIndex(of: s.id) {
                state.enabledSites.remove(at: i)
            } else {
                state.enabledSites.append(s.id)
            }
            let json = (try? JSONEncoder().encode(state.enabledSites))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            Task {
                _ = try? await API.shared.request("/api/settings", body: ["enabled_sites": json]) as OKResponse
            }
        } label: {
            HStack(spacing: 4) {
                Circle().fill(Color(hex: s.color)).frame(width: 7, height: 7)
                Text(s.name).font(.system(size: 12))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(on ? Theme.accent.opacity(0.18) : Color.secondary.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.accent : Color.secondary.opacity(0.3)))
        }
        .buttonStyle(.plain)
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

    private func groupCard(_ g: SearchGroup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: g.siteName,
                          trailing: g.ok ? "\(g.results.count) 条结果" : "⚠ \(g.error ?? "失败")",
                          trailingColor: g.ok ? .secondary : Theme.danger)
            if g.ok {
                ForEach(g.results.prefix(8)) { r in
                    SearchResultRow(result: r,
                                    hovered: vm.hoveredID == r.id,
                                    downloading: vm.downloading.contains(r.id),
                                    onHover: { h in vm.hoveredID = h ? r.id : nil },
                                    onDetail: { vm.detailTarget = r },
                                    onDownload: { Task { await downloadResult(r) } },
                                    onWatch: { vm.bindTarget = r })
                    if r.id != g.results.prefix(8).last?.id {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
        .cardStyle()
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func downloadResult(_ r: SearchResult) async {
        guard !vm.downloading.contains(r.id) else { return }
        vm.downloading.insert(r.id)
        defer { vm.downloading.remove(r.id) }
        do {
            let resp: DownloadResponse = try await API.shared.request("/api/download", body: [
                "site_id": r.site, "site_url": r.url, "app_name": r.name,
                "version": r.version ?? "", "cracker": r.cracker ?? "",
            ])
            state.showToast(resp.message ?? "已处理", isError: resp.mode == "failed")
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }
}

struct SearchResultRow: View {
    let result: SearchResult
    let hovered: Bool
    let downloading: Bool
    let onHover: (Bool) -> Void
    let onDetail: () -> Void
    let onDownload: () -> Void
    let onWatch: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AppIconView(icon: result.icon, name: result.name, size: 30)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(result.name).fontWeight(.semibold)
                    if let v = result.version, !v.isEmpty {
                        Text("v\(v)").font(.caption).monospaced().foregroundColor(Theme.accent)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Button("详情", action: onDetail).help("查看下载链接与破解信息")
                        Button {
                            onDownload()
                        } label: {
                            if downloading { ProgressView().controlSize(.small) }
                            else { Label("下载", systemImage: "arrow.down.circle") }
                        }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(downloading)
                        Button("追踪", action: onWatch).help("绑定到本机应用, 开始追踪更新")
                    }
                    .opacity(hovered ? 1 : 0.8)
                }
                FlowLayout(spacing: 6, lineSpacing: 5) {
                    if let d = result.date, !d.isEmpty {
                        MetaChip(icon: "calendar", text: d)
                    }
                    if let c = result.cracker, !c.isEmpty {
                        MetaChip(icon: "puzzlepiece", text: "破解: \(c)")
                    }
                    if let s = result.size, !s.isEmpty {
                        MetaChip(icon: "internaldrive", text: s)
                    }
                    if let compat = result.compat, !compat.isEmpty {
                        MetaChip(icon: "desktopcomputer", text: "macOS \(compat)")
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
    }
}

/// 雷达扫描动画 (搜索/检查中的品牌化加载指示, TimelineView 驱动无需状态)
struct RadarSpinner: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = (t.truncatingRemainder(dividingBy: 1.4)) / 1.4 * 360
            ZStack {
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.25), lineWidth: 2)
                    .frame(width: 56, height: 56)
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.15), lineWidth: 2)
                    .frame(width: 38, height: 38)
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 5, height: 5)
                SweepShape()
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.5), Theme.accent.opacity(0)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(angle))
            }
        }
        .frame(width: 56, height: 56)
    }

    struct SweepShape: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let center = CGPoint(x: rect.midX, y: rect.midY)
            p.move(to: center)
            p.addArc(center: center, radius: rect.width / 2,
                     startAngle: .degrees(-30), endAngle: .degrees(0), clockwise: false)
            p.closeSubpath()
            return p
        }
    }
}

// MARK: - 下载记录页

@MainActor
final class HistoryVM: ObservableObject {
    @Published var items: [HistoryItem] = []
    @Published var rbTasks: [RayburstTask] = []
    var timer: Timer?
}

struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var vm = HistoryVM()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !vm.rbTasks.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionHeader(title: "Rayburst 任务", trailing: "\(vm.rbTasks.count) 个进行中",
                                      trailingColor: Theme.accent)
                        ForEach(vm.rbTasks) { t in
                            HStack {
                                Text(t.name ?? t.gid).lineLimit(1).font(.system(size: 13))
                                Spacer()
                                ProgressView(value: t.progress / 100).frame(width: 140)
                                Text("\(Int(t.progress))%")
                                    .font(.caption.monospaced()).foregroundColor(.secondary)
                                Text(label(t.state)).font(.caption).foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        }
                    }
                    .cardStyle()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                }

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        SectionHeader(title: "下载记录")
                            .padding(.top, 0)
                        Spacer()
                        Button("导出 JSON") { Task { await export() } }
                            .controlSize(.small)
                            .help("导出到 ~/Library/Application Support/Blip/export.json")
                            .padding(.trailing, 12)
                    }
                    if vm.items.isEmpty {
                        Text("暂无记录").font(.caption).foregroundColor(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                    } else {
                        ForEach(vm.items) { h in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(h.appName ?? "(未知)").fontWeight(.medium)
                                        if let v = h.version, !v.isEmpty {
                                            Text("v\(v)").font(.caption).monospaced().foregroundColor(Theme.accent)
                                        }
                                        Text(h.status == "pushed" ? "Rayburst" : (h.status == "opened" ? "浏览器" : (h.status ?? "")))
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 7).padding(.vertical, 1)
                                            .background(Color.secondary.opacity(0.14), in: Capsule())
                                    }
                                    HStack(spacing: 10) {
                                        if let sid = h.siteId, let s = state.sites.first(where: { $0.id == sid }) {
                                            SiteTag(name: s.name, colorHex: s.color)
                                        }
                                        if let c = h.cracker, !c.isEmpty {
                                            Text("破解: \(c)").font(.caption).foregroundColor(.secondary)
                                        }
                                        if let t = h.createdAt {
                                            Text(t).font(.caption).foregroundColor(.secondary)
                                        }
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            if h.id != vm.items.last?.id {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                }
                .cardStyle()
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            }
            .padding(16)
        }
        .background(Theme.bg)
        .task { await reload(); startTimer() }
        .onDisappear { vm.timer?.invalidate(); vm.timer = nil }
    }

    private func label(_ s: String) -> String {
        switch s {
        case "active": return "下载中"
        case "done": return "完成"
        case "error": return "出错"
        default: return s
        }
    }

    private func startTimer() {
        vm.timer?.invalidate()
        vm.timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in await fetchTasks() }
        }
    }

    private func fetchTasks() async {
        struct Wrapper: Codable { let tasks: [RayburstTask] }
        if let w: Wrapper = try? await API.shared.request("/api/rayburst/tasks") {
            vm.rbTasks = w.tasks.filter { $0.state == "active" }
        }
    }

    private func reload() async {
        struct Wrapper: Codable { let items: [HistoryItem] }
        if let w: Wrapper = try? await API.shared.request("/api/history") {
            vm.items = w.items
        }
        await fetchTasks()
    }

    private func export() async {
        struct R: Codable { let path: String }
        if let r: R = try? await API.shared.request("/api/export") {
            state.showToast("已导出: \(r.path)")
        }
    }
}
