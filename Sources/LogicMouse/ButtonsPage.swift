import CoreTransferable
import LogicMouseCore
import SwiftUI

/// 从动作库拖到按键上的内容。
struct BindingPayload: Codable, Transferable {
    let bytes: [UInt8]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

struct ButtonsPage: View {
    let model: AppModel
    let profile: OnboardProfile

    var body: some View {
        HStack(spacing: 0) {
            ActionLibrary(model: model, button: selectedButton, layer: model.layer,
                          binding: profile[model.layer, model.selectedButton])
                .frame(width: 300)
            Divider()
            VStack(spacing: 0) {
                LayerPicker(layer: model.layer, hasGShiftKey: hasGShiftKey, select: model.setLayer)
                    .padding(.top, 14)
                MouseMap(callouts: callouts, selected: model.selectedButton,
                         select: { model.selectedButton = $0 },
                         drop: { model.bind(ButtonBinding(bytes: $0.bytes), to: $1) })
                    .padding(16)
                Text("点选按键后在左侧选择动作，也可以把动作拖过来。按一下鼠标上的按键即可选中它（左右键除外）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedButton: PhysicalButton {
        PhysicalButton.g502X.first { $0.index == model.selectedButton } ?? PhysicalButton.g502X[0]
    }

    private var callouts: [Callout] {
        PhysicalButton.buttons(for: model.layer).map { button in
            let binding = profile[model.layer, button.index]
            return Callout(id: button.index, tag: button.tag, name: button.name, action: model.title(for: binding),
                           symbol: model.symbol(for: binding),
                           isSet: binding != .unset, isCustom: binding != button.factoryBinding(in: model.layer))
        }
    }

    private var hasGShiftKey: Bool {
        PhysicalButton.normalLayer.contains { profile[.normal, $0.index] == .function(.gShift) }
    }
}

private struct LayerPicker: View {
    let layer: Layer
    let hasGShiftKey: Bool
    let select: (Layer) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Picker("层", selection: Binding(get: { layer }, set: { select($0) })) {
                Text("普通").tag(Layer.normal)
                Text("按住 G-Shift").tag(Layer.gShift)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            Label("还没有按键设为 G-Shift，这一层暂时无法触发", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.orange)
                .opacity(layer == .gShift && !hasGShiftKey ? 1 : 0)
        }
    }
}

// MARK: 鼠标示意图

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
private struct MouseMap: View {
    let callouts: [Callout]
    let selected: Int
    let select: (Int) -> Void
    let drop: (BindingPayload, Int) -> Void
    @State private var hovered: Int?

    private static let leftOrder = [0, 9, 10, 4, 5, 3]
    private static let rightOrder = [12, 1, 6, 2, 7, 11, 8]

    var body: some View {
        GeometryReader { geometry in
            let layout = MapLayout(size: geometry.size,
                                   left: Self.leftOrder.filter { id in callouts.contains { $0.id == id } },
                                   right: Self.rightOrder.filter { id in callouts.contains { $0.id == id } })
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

private struct MapLayout: Equatable {
    static let cardHeight: CGFloat = 50
    /// 示意图自身的坐标范围。
    static let art = CGSize(width: 100, height: 150)

    static let spots: [Int: CGRect] = [
        0: CGRect(x: 24, y: 6, width: 25, height: 52), 1: CGRect(x: 59, y: 6, width: 27, height: 52),
        9: CGRect(x: 15, y: 14, width: 7, height: 15), 10: CGRect(x: 15, y: 31, width: 7, height: 15),
        12: CGRect(x: 51, y: 9, width: 6, height: 7), 6: CGRect(x: 49.8, y: 18, width: 2.4, height: 13),
        2: CGRect(x: 52.8, y: 18, width: 2.4, height: 13), 7: CGRect(x: 55.8, y: 18, width: 2.4, height: 13),
        11: CGRect(x: 51, y: 33, width: 6, height: 7), 8: CGRect(x: 50, y: 46, width: 8, height: 11),
        4: CGRect(x: 6, y: 52, width: 7, height: 15), 5: CGRect(x: 14, y: 56, width: 7, height: 18),
        3: CGRect(x: 14, y: 77, width: 7, height: 18),
    ]

    /// 引线落点，错开排列以免互相交叉；没有列出的落在按键中心。
    static let anchors: [Int: CGPoint] = [
        0: CGPoint(x: 31, y: 12), 1: CGPoint(x: 79, y: 13),
        6: CGPoint(x: 51, y: 20.5), 2: CGPoint(x: 54, y: 24.5), 7: CGPoint(x: 57, y: 28.5),
    ]

    let size: CGSize
    let left: [Int]
    let right: [Int]

    private var cardWidth: CGFloat { min(190, size.width * 0.255) }

    var scale: CGFloat {
        let middle = size.width - cardWidth * 2 - 70
        return min(size.height / Self.art.height, max(middle, 60) / Self.art.width)
    }

    var origin: CGPoint {
        CGPoint(x: (size.width - Self.art.width * scale) / 2, y: (size.height - Self.art.height * scale) / 2)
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
            .filter { Self.spots[$0]?.insetBy(dx: -1, dy: -1).contains(p) == true }
            .min { abs(Self.spots[$0]!.midX - p.x) < abs(Self.spots[$1]!.midX - p.x) }
    }

    /// 从标注卡片到按键的引线：先水平、再斜向按键。
    func leader(_ id: Int) -> (path: Path, end: CGPoint) {
        let card = cardFrame(id)
        let spot = Self.spots[id] ?? .zero
        let isLeft = left.contains(id)
        let anchor = Self.anchors[id] ?? CGPoint(x: spot.midX, y: spot.midY)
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
            shadow.fill(Self.shell, with: .style(.background.secondary))
            art.fill(Self.shell, with: .linearGradient(Gradient(colors: [.primary.opacity(0.05), .primary.opacity(0.16)]),
                                                       startPoint: CGPoint(x: 30, y: 0), endPoint: CGPoint(x: 70, y: 150)))
            art.stroke(Self.shell, with: .color(.primary.opacity(0.28)), lineWidth: 0.5)
            art.stroke(Self.seams, with: .color(.primary.opacity(0.14)), lineWidth: 0.5)
            for (id, rect) in MapLayout.spots {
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

    /// 外壳上的分缝：左右键后沿和掌托边线。
    private static let seams: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 23, y: 61))
        p.addQuadCurve(to: CGPoint(x: 89, y: 61), control: CGPoint(x: 55, y: 71))
        p.move(to: CGPoint(x: 23, y: 61))
        p.addCurve(to: CGPoint(x: 30, y: 134), control1: CGPoint(x: 27, y: 88), control2: CGPoint(x: 24, y: 112))
        return p
    }()

    private static let shell: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 30, y: 2))
        p.addLine(to: CGPoint(x: 80, y: 2))
        p.addCurve(to: CGPoint(x: 91, y: 70), control1: CGPoint(x: 92, y: 10), control2: CGPoint(x: 89, y: 45))
        p.addCurve(to: CGPoint(x: 56, y: 148), control1: CGPoint(x: 95, y: 115), control2: CGPoint(x: 85, y: 148))
        p.addCurve(to: CGPoint(x: 12, y: 106), control1: CGPoint(x: 30, y: 148), control2: CGPoint(x: 15, y: 132))
        p.addCurve(to: CGPoint(x: 12, y: 48), control1: CGPoint(x: 1, y: 88), control2: CGPoint(x: 2, y: 62))
        p.addCurve(to: CGPoint(x: 30, y: 2), control1: CGPoint(x: 13, y: 24), control2: CGPoint(x: 13, y: 8))
        p.closeSubpath()
        return p
    }()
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
                        Text(callout.tag).font(.caption2.monospaced().bold())
                        Text(callout.name).font(.caption)
                    }
                    .foregroundStyle(.secondary)
                    Text(callout.action)
                        .fontWeight(callout.isCustom ? .semibold : .regular)
                        .foregroundStyle(callout.isSet ? .primary : .tertiary)
                        .lineLimit(1)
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
