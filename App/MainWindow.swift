import SwiftUI

// MARK: - 主窗口

enum Page: String, CaseIterable, Identifiable {
    case apps, watch, search, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .apps: return "已装应用"
        case .watch: return "追踪列表"
        case .search: return "搜索下载"
        case .history: return "下载记录"
        }
    }
    var icon: String {
        switch self {
        case .apps: return "square.grid.2x2"
        case .watch: return "target"
        case .search: return "magnifyingglass"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class MainVM: ObservableObject {
    // sidebar List 的 selection 必须是可选类型, 非可选时点击不会更新 (SwiftUI 坑)
    @Published var page: Page? = .watch
    @Published var showSettings = false
}

struct MainWindowView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var vm = MainVM()

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .frame(minWidth: 980, minHeight: 620)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $vm.showSettings) { SettingsSheet() }
    }

    // MARK: 侧栏

    private var sidebar: some View {
        VStack(spacing: 6) {
            brandBlock
            pageNav
            Spacer()
        }
        .padding(10)
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebarBg)
        .safeAreaInset(edge: .bottom) {
            sidebarFooter
        }
    }

    private var brandBlock: some View {
        HStack(spacing: 9) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            Text("Blip")
                .font(.system(size: 13, weight: .bold))
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 10)
    }

    private func pageRow(_ p: Page) -> some View {
        let selected = vm.page == p
        return Button {
            vm.page = p
        } label: {
            HStack(spacing: 9) {
                Image(systemName: p.icon)
                    .frame(width: 18)
                    .foregroundColor(selected ? Theme.accent : Theme.textSecondary)
                Text(p.title)
                    .fontWeight(selected ? .semibold : .regular)
                Spacer()
                if p == .watch && state.updateCount > 0 {
                    Text("\(state.updateCount)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Theme.update.opacity(0.22), in: Capsule())
                        .foregroundColor(Theme.update)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                selected ? Theme.accent.opacity(0.20) : Color.clear,
                in: RoundedRectangle(cornerRadius: Theme.radiusSm)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(selected ? .primary : Theme.textSecondary)
    }

    private var pageNav: some View {
        VStack(spacing: 4) {
            ForEach(Page.allCases) { p in
                pageRow(p)
            }
        }
    }

    private var sidebarFooter: some View {
        VStack(spacing: 8) {
            Button {
                Task { await state.checkAll() }
            } label: {
                HStack {
                    if state.checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(state.checking ? "检查中…" : "检查全部更新")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(state.checking || !state.connected)
            .help("并发检查所有追踪项 (⌘R)")

            HStack {
                Circle()
                    .fill(state.connected ? Theme.ok : Theme.danger)
                    .frame(width: 7, height: 7)
                Text(state.connected ? "守护进程已连接" : "守护进程未连接")
                    .font(.caption2).foregroundColor(.secondary)
                Spacer()
                Button {
                    vm.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("设置")
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
    }

    // MARK: 详情区

    private var detail: some View {
        Group {
            switch vm.page {
            case .apps: AppsView()
            case .search: SearchView()
            case .history: HistoryView()
            default: WatchView()
            }
        }
        .navigationTitle(vm.page?.title ?? "追踪列表")
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if state.updateCount > 0 {
                    Text("\(state.updateCount) 个应用有更新")
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Theme.update.opacity(0.18), in: Capsule())
                        .foregroundColor(Theme.update)
                }
                Button {
                    Task { await state.checkAll() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .help("检查全部更新")
                .disabled(state.checking)
            }
        }
        .overlay(alignment: .bottom) {
            ToastOverlay(toast: state.toast)
        }
        .background(Theme.bg)
    }
}

// MARK: - 通用小组件

extension NSColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(srgbRed: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }
}

/// 应用图标 (站点/本机 icon 路径, 失败时显示首字母)
struct AppIconView: View {
    let icon: String?
    let name: String
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            if let icon, !icon.isEmpty,
               let url = URL(string: API.shared.base.absoluteString + icon) {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24)
                .fill(LinearGradient(colors: [Color(hex: "#3d4a5f"), Color(hex: "#2a3342")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(String((name.first ?? "?").uppercased()))
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundColor(.white)
        }
    }
}

/// 状态胶囊
struct StatusBadge: View {
    let status: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName).font(.system(size: 9, weight: .bold))
            Text(label).font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.16), in: Capsule())
        .foregroundColor(color)
    }

    private var iconName: String {
        switch status {
        case "update": return "arrow.down.circle.fill"
        case "ok": return "checkmark.circle.fill"
        case "error": return "exclamationmark.triangle.fill"
        default: return "circle.dashed"
        }
    }

    private var label: String {
        switch status {
        case "update": return "有更新"
        case "ok": return "已最新"
        case "error": return "出错"
        case "missing": return "应用缺失"
        default: return "未绑定"
        }
    }

    private var color: Color {
        switch status {
        case "update": return Theme.update
        case "ok": return Theme.ok
        case "error": return Theme.danger
        default: return .secondary
        }
    }
}

/// 站点小标签 (彩色圆点 + 名称)
struct SiteTag: View {
    let name: String
    let colorHex: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color(hex: colorHex)).frame(width: 8, height: 8)
            Text(name).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
        }
    }
}

/// Toast 浮层
struct ToastOverlay: View {
    let toast: AppState.ToastMessage?

    var body: some View {
        VStack {
            Spacer()
            if let toast {
                HStack(spacing: 8) {
                    Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundColor(toast.isError ? Theme.danger : Theme.ok)
                    Text(toast.text).font(.system(size: 13))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            }
        }
        .padding(.bottom, 24)
        .allowsHitTesting(false)
    }
}

/// 空态提示
func emptyHint(_ icon: String, _ text: String) -> some View {
    VStack(spacing: 12) {
        ZStack {
            Circle()
                .fill(Theme.accent.opacity(0.10))
                .frame(width: 72, height: 72)
            Image(systemName: emptyIconName(icon))
                .font(.system(size: 30, weight: .light))
                .foregroundColor(Theme.accent)
        }
        Text(text).foregroundColor(.secondary)
            .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
}

private func emptyIconName(_ emoji: String) -> String {
    switch emoji {
    case "⏳": return "hourglass"
    case "🎯": return "target"
    case "🔍": return "magnifyingglass"
    case "📭": return "tray"
    case "🗂️": return "clock.arrow.circlepath"
    default: return "tray"
    }
}
