/// MX 按键要执行的动作，由软件代为执行。
public enum MXAction: Hashable, Sendable, Codable {
    case binding(ButtonBinding)
    case software(SoftwareAction)
    /// 连按两下修饰键。
    case doubleTap(KeyModifiers)

    /// 需要“辅助功能”权限：要向系统发送按键或点击。
    public var needsAccessibility: Bool {
        switch self {
        case .binding(let binding): binding != .unset
        case .doubleTap: true
        case .software: false
        }
    }
}

/// 一套 MX 设置。没有列出的操作保持鼠标原来的功能。
public struct MXProfile: Hashable, Sendable, Codable {
    public private(set) var actions: [MXButton: MXAction] = [:]
    /// nil 表示不改：应用配置沿用默认配置，默认配置沿用鼠标原来的值。
    public var dpi: Int?

    public init() {}

    public subscript(button: MXButton) -> MXAction? {
        get { actions[button] }
        set { actions[button] = newValue }
    }

    public var usesGestures: Bool { MXButton.gestures.contains { actions[$0] != nil } }
    public var usesThumbWheel: Bool { MXButton.thumbWheel.contains { actions[$0] != nil } }
}

public struct MXAppProfile: Hashable, Sendable, Codable, Identifiable {
    public let bundleID: String
    public let name: String
    public let path: String
    public var profile: MXProfile
    public var id: String { bundleID }
}

/// MX 鼠标的全部设置，保存在电脑上。
public struct MXSettings: Hashable, Sendable, Codable {
    public private(set) var base = MXProfile()
    public private(set) var apps: [MXAppProfile] = []

    public init() {}

    /// 指定应用的配置；nil 或没有单独设置的应用使用默认配置。
    public subscript(app bundleID: String?) -> MXProfile {
        get { apps.first { $0.bundleID == bundleID }?.profile ?? base }
        set {
            if let i = apps.firstIndex(where: { $0.bundleID == bundleID }) { apps[i].profile = newValue } else { base = newValue }
        }
    }

    public func dpi(for bundleID: String?) -> Int? { self[app: bundleID].dpi ?? base.dpi }

    /// 新的应用配置从默认配置复制，之后各改各的。已有的不会被覆盖。
    public mutating func addApp(bundleID: String, name: String, path: String) {
        guard !apps.contains(where: { $0.bundleID == bundleID }) else { return }
        var profile = base
        profile.dpi = nil
        apps.append(MXAppProfile(bundleID: bundleID, name: name, path: path, profile: profile))
    }

    public mutating func removeApp(_ bundleID: String) { apps.removeAll { $0.bundleID == bundleID } }
}

extension ButtonBinding: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let bytes = try container.decode([UInt8].self)
        guard bytes.count == 4 else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "应为 4 字节") }
        self.init(bytes: bytes)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bytes)
    }
}
