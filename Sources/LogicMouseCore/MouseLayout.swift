/// 有线版 G502 X 的物理按键。`index` 是板载内存中的顺序。
public struct PhysicalButton: Identifiable, Hashable, Sendable {
    public let index: Int
    public let tag: String
    public let name: String
    /// 滚轮上下滚动只在 G-Shift 层里可以改。
    public let gShiftOnly: Bool
    public var id: Int { index }

    /// 出厂时的动作。
    public func factoryBinding(in layer: Layer) -> ButtonBinding {
        guard layer == .normal else { return .unset }
        return switch index {
        case 0: .mouse(0x01)
        case 1: .mouse(0x02)
        case 2: .mouse(0x04)
        case 3: .mouse(0x08)
        case 4: .function(.dpiShift)
        case 5: .mouse(0x10)
        case 6: .function(.tiltLeft)
        case 7: .function(.tiltRight)
        case 8: .function(.profileCycle)
        case 9: .function(.dpiUp)
        case 10: .function(.dpiDown)
        default: .unset
        }
    }

    init(_ index: Int, _ tag: String, _ name: String.LocalizationValue, gShiftOnly: Bool = false) {
        self.index = index
        self.tag = tag
        self.name = String(localized: name)
        self.gShiftOnly = gShiftOnly
    }

    public static let g502X: [PhysicalButton] = [
        .init(0, "G1", "左键"),
        .init(1, "G2", "右键"),
        .init(2, "G3", "滚轮按下"),
        .init(3, "G4", "侧键（后）"),
        .init(5, "G5", "侧键（前）"),
        .init(4, "G6", "拇指瞄准键"),
        .init(10, "G7", "左键旁（后）"),
        .init(9, "G8", "左键旁（前）"),
        .init(8, "G9", "滚轮后方"),
        .init(6, "◀", "滚轮左倾"),
        .init(7, "▶", "滚轮右倾"),
        .init(12, "▲", "滚轮向上", gShiftOnly: true),
        .init(11, "▼", "滚轮向下", gShiftOnly: true),
    ]

    public static let normalLayer = g502X.filter { !$0.gShiftOnly }

    public static func buttons(for layer: Layer) -> [PhysicalButton] {
        layer == .normal ? normalLayer : g502X
    }
}
