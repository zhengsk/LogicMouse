import Foundation

public struct AppRule: Codable, Hashable, Sendable, Identifiable {
    public let bundleID: String
    public let name: String
    public let path: String
    public var profile: Int
    public var id: String { bundleID }

    public init(bundleID: String, name: String, path: String, profile: Int) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.profile = profile
    }
}

/// 保存在电脑上的附加信息：配置名称，以及哪些应用使用哪套配置。
public struct ProfileBook: Codable, Hashable, Sendable {
    public private(set) var names: [Int: String] = [:]
    public private(set) var rules: [AppRule] = []
    /// 没有单独设置的应用使用的配置。只在存在应用规则时有意义。
    public var defaultProfile: Int?
    public var showsOverlay = true

    public init() {}

    public func name(of profile: Int) -> String { names[profile] ?? String(localized: "配置 \(profile)") }

    public mutating func rename(_ profile: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[profile] = trimmed.isEmpty ? nil : trimmed
    }

    public func rules(for profile: Int) -> [AppRule] { rules.filter { $0.profile == profile } }

    /// 一个应用只能对应一套配置，重复添加时改为新的。
    public mutating func assign(_ rule: AppRule) {
        rules.removeAll { $0.bundleID == rule.bundleID }
        rules.append(rule)
    }

    public mutating func removeRule(_ bundleID: String) { rules.removeAll { $0.bundleID == bundleID } }

    /// 切到某个应用时应使用的配置；没有任何规则时返回 nil，表示不干预。
    public func target(for bundleID: String?) -> Int? {
        guard !rules.isEmpty else { return nil }
        return rules.first { $0.bundleID == bundleID }?.profile ?? defaultProfile
    }
}
