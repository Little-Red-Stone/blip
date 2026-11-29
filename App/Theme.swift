import SwiftUI

// MARK: - 设计 Tokens (Style 2: 深色卡片风, Linear/Raycast)

enum Theme {
    // 背景
    static let bg = Color(hex: "#0e1116")          // 窗口底色
    static let sidebarBg = Color(hex: "#12161d")   // 侧栏
    static let card = Color(hex: "#161b22")        // 卡片
    static let cardHover = Color(hex: "#1e2530")   // 卡片悬停
    static let border = Color(hex: "#26303f")      // 描边

    // 强调 / 状态
    static let accent = Color(hex: "#4f8cff")      // 电光蓝
    static let update = Color(hex: "#ff9f43")      // 有更新 (橙)
    static let ok = Color(hex: "#34c77b")          // 已最新 (绿)
    static let danger = Color(hex: "#ff5c5c")      // 出错 (红)
    static let textSecondary = Color(hex: "#8a94a6")

    static let radius: CGFloat = 12
    static let radiusSm: CGFloat = 8
}

// MARK: - 卡片样式 (描边 + 悬停高亮)

struct CardStyle: ViewModifier {
    let hovered: Bool

    func body(content: Content) -> some View {
        content
            .background(hovered ? Theme.cardHover : Theme.card,
                        in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .strokeBorder(hovered ? Theme.accent.opacity(0.45) : Theme.border,
                                  lineWidth: 1)
            )
    }
}

extension View {
    func cardStyle(hovered: Bool = false) -> some View {
        modifier(CardStyle(hovered: hovered))
    }
}

// MARK: - 自动换行流式布局 (元数据 chip 用)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxWidth, maxX), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 元数据信息 chip (统一样式, 自动换行, 永不压缩)
struct MetaChip: View {
    let icon: String
    let text: String
    var color: Color = .secondary
    var monospacedValue = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9))
            Text(text).font(monospacedValue ? .system(size: 11).monospaced() : .system(size: 11))
        }
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        .fixedSize()
    }
}

// MARK: - 区块标题 (卡片头部)

struct SectionHeader: View {
    let title: String
    var trailing: String? = nil
    var trailingColor: Color = .secondary

    var body: some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            if let trailing {
                Text(trailing).font(.caption).foregroundColor(trailingColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.05))
    }
}
