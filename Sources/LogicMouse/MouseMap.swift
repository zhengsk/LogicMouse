import SwiftUI

struct Callout: Identifiable, Equatable {
    let id: Int
    let tag: String
    let name: String
    let action: String
    let symbol: String
    let isSet: Bool
    let isCustom: Bool
}

/// 中间是鼠标俯视图，两侧是按键标注，用引线相连。
struct MouseMap: View {
    let art: MouseArt
    let callouts: [Callout]
    let selected: Int
    let select: (Int) -> Void
    let drop: (BindingPayload, Int) -> Void
    @State private var hovered: Int?

    var body: some View {
        GeometryReader { geometry in
            let layout = MapLayout(art: art, size: geometry.size,
                                   left: art.leftOrder.filter { id in callouts.contains { $0.id == id } },
                                   right: art.rightOrder.filter { id in callouts.contains { $0.id == id } })
            ZStack(alignment: .topLeading) {
                MouseDrawing(layout: layout, selected: selected, hovered: hovered)
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { hovered = layout.button(at: point) } else { hovered = nil }
                    }
                    .onTapGesture { point in
                        if let id = layout.button(at: point) { select(id) }
                    }
                ForEach(callouts) { callout in
                    let frame = layout.cardFrame(callout.id)
                    CalloutCard(callout: callout, isSelected: callout.id == selected, isHovered: callout.id == hovered,
                                hover: { hovered = $0 ? callout.id : nil },
                                select: { select(callout.id) }, drop: { drop($0, callout.id) })
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }
}

private struct MapLayout {
    static let cardHeight: CGFloat = 50
    let art: MouseArt
    let size: CGSize
    let left: [Int]
    let right: [Int]

    private var cardWidth: CGFloat { min(190, size.width * 0.255) }

    var scale: CGFloat {
        let middle = size.width - cardWidth * 2 - 70
        return min(size.height / MouseArt.size.height, max(middle, 60) / MouseArt.size.width)
    }

    var origin: CGPoint {
        CGPoint(x: (size.width - MouseArt.size.width * scale) / 2, y: (size.height - MouseArt.size.height * scale) / 2)
    }

    func cardFrame(_ id: Int) -> CGRect {
        let isLeft = left.contains(id)
        let column = isLeft ? left : right
        let row = CGFloat(column.firstIndex(of: id) ?? 0)
        let step = min(size.height / CGFloat(max(column.count, 1)), Self.cardHeight + 26)
        let top = (size.height - step * CGFloat(column.count)) / 2
        return CGRect(x: isLeft ? 0 : size.width - cardWidth, y: top + step * row + (step - Self.cardHeight) / 2,
                      width: cardWidth, height: Self.cardHeight)
    }

    /// 某个位置上的按键。滚轮的三个区域很窄，所以判定范围稍大一些，取最近的。
    func button(at point: CGPoint) -> Int? {
        let p = CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
        return (left + right)
            .filter { art.spots[$0]?.insetBy(dx: -1, dy: -1).contains(p) == true }
            .min { abs(art.spots[$0]!.midX - p.x) < abs(art.spots[$1]!.midX - p.x) }
    }

    /// 从标注卡片到按键的引线：先水平、再斜向按键。
    func leader(_ id: Int) -> (path: Path, end: CGPoint) {
        let card = cardFrame(id)
        let spot = art.spots[id] ?? .zero
        let isLeft = left.contains(id)
        let anchor = art.anchors[id] ?? CGPoint(x: spot.midX, y: spot.midY)
        let end = CGPoint(x: origin.x + anchor.x * scale, y: origin.y + anchor.y * scale)
        let start = CGPoint(x: isLeft ? card.maxX : card.minX, y: card.midY)
        var path = Path()
        path.move(to: start)
        path.addLine(to: CGPoint(x: start.x + (isLeft ? 16 : -16), y: start.y))
        path.addLine(to: end)
        return (path, end)
    }
}

private struct MouseDrawing: View {
    let layout: MapLayout
    let selected: Int
    let hovered: Int?

    var body: some View {
        Canvas { context, _ in
            var art = context
            art.translateBy(x: layout.origin.x, y: layout.origin.y)
            art.scaleBy(x: layout.scale, y: layout.scale)
            var shadow = art
            shadow.addFilter(.shadow(color: .black.opacity(0.22), radius: 5 * layout.scale, y: 3 * layout.scale))
            shadow.fill(layout.art.shell, with: .style(.background.secondary))
            art.fill(layout.art.shell, with: .linearGradient(Gradient(colors: [.primary.opacity(0.05), .primary.opacity(0.16)]),
                                                       startPoint: CGPoint(x: 30, y: 0), endPoint: CGPoint(x: 70, y: 150)))
            art.stroke(layout.art.shell, with: .color(.primary.opacity(0.28)), lineWidth: 0.5)
            art.stroke(layout.art.seams, with: .color(.primary.opacity(0.14)), lineWidth: 0.5)
            for (id, rect) in layout.art.spots {
                let radius = min(rect.width, rect.height) * 0.35
                art.fill(Path(roundedRect: rect, cornerRadius: radius),
                         with: id == selected ? .style(.tint) : .color(.primary.opacity(id == hovered ? 0.34 : 0.15)))
            }
            for id in layout.left + layout.right {
                let leader = layout.leader(id)
                let isSelected = id == selected
                let isHovered = id == hovered
                let shading: GraphicsContext.Shading = isSelected ? .style(.tint) : .color(.secondary.opacity(isHovered ? 0.9 : 0.4))
                context.stroke(leader.path, with: shading, lineWidth: isSelected ? 1.6 : isHovered ? 1.2 : 0.8)
                let dot: CGFloat = isSelected ? 3 : 2
                context.fill(Path(ellipseIn: CGRect(x: leader.end.x - dot, y: leader.end.y - dot, width: dot * 2, height: dot * 2)),
                             with: isSelected ? .color(.white) : shading)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CalloutCard: View {
    let callout: Callout
    let isSelected: Bool
    let isHovered: Bool
    let hover: (Bool) -> Void
    let select: () -> Void
    let drop: (BindingPayload) -> Void
    @State private var isTargeted = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 9) {
                Image(systemName: callout.symbol)
                    .foregroundStyle(callout.isSet ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if !callout.tag.isEmpty { Text(callout.tag).font(.caption2.monospaced().bold()) }
                        Text(callout.name).font(.caption).lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                    Text(callout.action)
                        .fontWeight(callout.isCustom ? .semibold : .regular)
                        .foregroundStyle(callout.isSet ? .primary : .tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(isTargeted ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.background.secondary), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected || isTargeted ? AnyShapeStyle(.tint) : isHovered ? AnyShapeStyle(.secondary) : AnyShapeStyle(.separator),
                              lineWidth: isSelected ? 2 : 1)
        }
        .onHover(perform: hover)
        .dropDestination(for: BindingPayload.self) { items, _ in
            guard let item = items.first, item.bytes.count == 4 else { return false }
            drop(item)
            return true
        } isTargeted: { isTargeted = $0 }
        .help(callout.action)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
