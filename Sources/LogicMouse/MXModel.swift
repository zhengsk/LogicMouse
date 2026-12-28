import AppKit
import LogicMouseCore
import Observation

/// 管理 MX Master 3：接管按键、代为执行动作、按应用切换。
@MainActor
@Observable
final class MXModel {
    /// 连接过一次后保留，鼠标休眠断开时仍可以修改设置。
    private(set) var info: MXInfo?
    private(set) var isConnected = false
    private(set) var settings = MXSettings()
    /// 鼠标当前的 DPI。
    private(set) var dpi: Int?
    private(set) var canPostEvents = EventPoster.isAllowed
    private(set) var problem: String?

    /// 正在编辑的应用配置；nil 是默认配置。
    var selectedApp: String?
    var selectedButton = MXButton.gesture

    @ObservationIgnored private let mouse = MXMouse()
    @ObservationIgnored private var files = AppFiles()
    @ObservationIgnored private var frontApp: String?
    /// 鼠标里处于接管状态的按键。
    @ObservationIgnored private var diverted: Set<MXButton> = []
    /// 刚连上，还没有核对鼠标的实际状态。
    @ObservationIgnored private var needsSync = true
    /// 鼠标的出厂 DPI，没有设置 DPI 或退出时恢复成它。
    @ObservationIgnored private var factoryDPI: Int?
    /// 正按住的按键，以及松开时要执行的操作。
    @ObservationIgnored private var held: [MXButton: (@MainActor () -> Void)?] = [:]
    @ObservationIgnored private var applying: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var askedForAccess = false

    var needsShutDown: Bool { isConnected && (!diverted.isEmpty || dpi != factoryDPI) }
    var profile: MXProfile { settings[app: selectedApp] }

    // MARK: 连接

    func start() {
        guard !started else { return }
        started = true
        settings = files.loadMX()
        observeSystem()
        Task {
            while !MouseDevice.hasPermission { try? await Task.sleep(for: .seconds(1)) }
            do {
                for await event in try await mouse.start() { handle(event) }
            } catch { problem = error.localizedDescription }
        }
    }

    private func handle(_ event: MXEvent) {
        switch event {
        case .ready:
            // 接管状态可能已丢失，重新核对。
            releaseAll()
            needsSync = true
            isConnected = true
            apply(after: .zero)
        case .disconnected:
            applying?.cancel()
            releaseAll()
            diverted = []
            isConnected = false
            dpi = nil
        case .pressed(let buttons):
            for button in held.keys where !buttons.contains(button) { release(button) }
            for button in buttons where held[button] == nil { press(button) }
        }
    }

    // MARK: 执行动作

    private func press(_ button: MXButton) {
        switch settings[app: frontApp][button] {
        case .binding(let binding): held[button] = .some(EventPoster.press(binding))
        case .software(let action):
            held[button] = .some(nil)
            ActionRunner.run(action) { [weak self] in self?.problem = $0 }
        case nil: held[button] = .some(nil)
        }
    }

    private func release(_ button: MXButton) {
        if let action = held.removeValue(forKey: button) { action?() }
    }

    /// 断开或退出时必须松开，否则系统会以为按键一直按着。
    private func releaseAll() { held.keys.forEach(release) }

    // MARK: 把设置应用到鼠标

    /// 需要接管的按键。没有权限时不接管要发送按键的，保留鼠标原来的功能。
    private var wanted: Set<MXButton> {
        let profile = settings[app: frontApp]
        return Set(MXButton.allCases.filter { button in
            guard let action = profile[button] else { return false }
            return canPostEvents || !action.needsAccessibility
        })
    }

    private func apply(after delay: Duration) {
        guard isConnected else { return }
        let previous = applying
        previous?.cancel()
        applying = Task {
            await previous?.value
            try? await Task.sleep(for: delay)
            // 蓝牙刚连上时可能暂时没有响应，多试几次。
            for attempt in 1...4 {
                guard !Task.isCancelled, isConnected else { return }
                do {
                    try await configure()
                    problem = nil
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if attempt == 4 { problem = String(localized: "无法设置鼠标：\(error.localizedDescription)") }
                    try? await Task.sleep(for: .seconds(attempt))
                }
            }
        }
    }

    private func configure() async throws {
        if needsSync {
            info = try await mouse.identify()
            let reading = try await mouse.dpi()
            dpi = reading.current
            factoryDPI = reading.factory
            // 上次异常退出时，鼠标可能还处于接管状态。
            var actual: Set<MXButton> = []
            for button in MXButton.allCases where try await mouse.isDiverted(button) { actual.insert(button) }
            guard !Task.isCancelled else { return }
            diverted = actual
            needsSync = false
        }
        for button in MXButton.allCases where !Task.isCancelled {
            let isWanted = wanted.contains(button)
            guard isWanted != diverted.contains(button) else { continue }
            if !isWanted { release(button) }
            try await mouse.setDiverted(button, isWanted)
            if isWanted { diverted.insert(button) } else { diverted.remove(button) }
        }
        if let target = settings.dpi(for: frontApp) ?? factoryDPI, target != dpi, !Task.isCancelled {
            try await mouse.setDPI(target)
            dpi = try await mouse.dpi().current
        }
    }

    /// 退出前把按键交还给鼠标。鼠标可能在休眠，所以最多等 2 秒。
    func shutDown() async {
        releaseAll()
        guard needsShutDown else { return }
        applying?.cancel()
        var isDone = false
        Task {
            for button in diverted { try? await mouse.setDiverted(button, false) }
            if let factoryDPI, dpi != factoryDPI { try? await mouse.setDPI(factoryDPI) }
            isDone = true
        }
        let deadline = Date.now + 2
        while !isDone, .now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    // MARK: 修改设置

    func set(_ action: MXAction?, for button: MXButton) {
        selectedButton = button
        update { $0[app: selectedApp][button] = action }
        if action?.needsAccessibility == true, !canPostEvents, !askedForAccess {
            askedForAccess = true
            EventPoster.requestAccess()
        }
    }

    func setDPI(_ value: Int?) { update { $0[app: selectedApp].dpi = value } }

    func addApp(_ rule: AppRule) {
        update { $0.addApp(bundleID: rule.bundleID, name: rule.name, path: rule.path) }
        selectedApp = rule.bundleID
    }

    func removeApp(_ bundleID: String) {
        if selectedApp == bundleID { selectedApp = nil }
        update { $0.removeApp(bundleID) }
    }

    private func update(_ change: (inout MXSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        do { try files.saveMX(next) } catch { return problem = error.localizedDescription }
        settings = next
        // 拖动滑块时合并连续的修改。
        apply(after: .milliseconds(150))
    }

    // MARK: 系统状态

    private func observeSystem() {
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontAppChanged(to: id) }
        }
        // 授权后系统不会通知，只能定期查看。
        Task { [weak self] in
            while let self {
                let allowed = EventPoster.isAllowed
                if allowed != self.canPostEvents {
                    self.canPostEvents = allowed
                    self.apply(after: .zero)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func frontAppChanged(to bundleID: String?) {
        // 打开本软件调整设置时，保持原来应用的配置，方便对照。
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        frontApp = bundleID
        apply(after: .milliseconds(80))
    }
}

#if DEBUG
extension MXModel {
    static func demo() -> MXModel {
        let model = MXModel()
        model.started = true
        model.files.folder = URL.temporaryDirectory.appending(path: "LogicMouse-demo", directoryHint: .isDirectory)
        model.info = MXInfo(name: "MX Master 3", dpiRange: 200...4000, dpiStep: 50)
        model.isConnected = true
        model.canPostEvents = true
        model.dpi = 1000
        model.settings[app: nil][.gesture] = .binding(.keyboard(.control, 0x52))
        model.settings[app: nil][.wheelMode] = .binding(.consumer(0xCD))
        model.settings.addApp(bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app")
        return model
    }
}
#endif
