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
    /// 鼠标里各操作当前由谁处理。
    @ObservationIgnored private var reporting = Reporting()
    /// 刚连上，还没有核对鼠标的实际状态。
    @ObservationIgnored private var needsSync = true
    /// 鼠标的出厂 DPI，没有设置 DPI 或退出时恢复成它。
    @ObservationIgnored private var factoryDPI: Int?
    /// 正按住的按键，以及松开时要执行的操作。
    @ObservationIgnored private var held: [MXButton: (@MainActor () -> Void)?] = [:]
    /// 设置了手势时，从按下手势键到松开之间的移动。
    @ObservationIgnored private var gesture: GestureTracker?
    @ObservationIgnored private var wheel = WheelStepper()
    @ObservationIgnored private var applying: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var askedForAccess = false

    private struct Reporting: Equatable {
        /// 没有列出的由鼠标自己处理。
        var buttons: [MXButton: MXReporting] = [:]
        var thumbWheel = false
    }

    /// 手势和拇指滚轮还没有在真鼠标上验证，正式版不显示设置入口。调试时用 `--gestures` 打开。
    static let showsGestures: Bool = {
        #if DEBUG
        CommandLine.arguments.contains("--gestures")
        #else
        false
        #endif
    }()

    var needsShutDown: Bool { isConnected && (reporting != Reporting() || dpi != factoryDPI) }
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
        #if DEBUG
        // `--trace`：输出鼠标发来的事件，用于调整手势和滚轮的灵敏度。
        if CommandLine.arguments.contains("--trace") {
            print(String(format: "%.3f", Date.now.timeIntervalSince1970), event)
            fflush(stdout)
        }
        #endif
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
            reporting = Reporting()
            isConnected = false
            dpi = nil
        case .pressed(let buttons):
            for button in held.keys where !buttons.contains(button) { release(button) }
            for button in buttons where held[button] == nil { press(button) }
        case .moved(let dx, let dy):
            // 大约移动 3 毫米算一个手势，与 DPI 无关。
            if let direction = gesture?.move(dx: dx, dy: dy, distance: (dpi ?? 1000) / 8) { perform(direction) }
        case .thumbWheel(let delta):
            let steps = wheel.turn(delta)
            for _ in 0..<abs(steps) { perform(steps > 0 ? .thumbForward : .thumbBackward) }
        }
    }

    // MARK: 执行动作

    /// 按下并立即松开，用于手势和滚轮。
    private func perform(_ button: MXButton) {
        switch settings[app: frontApp][button] {
        case .binding(let binding): EventPoster.press(binding)?()
        case .software(let action): ActionRunner.run(action) { [weak self] in self?.problem = $0 }
        case .doubleTap(let modifiers): EventPoster.doubleTap(modifiers)
        case nil:
            // 滚轮只能整个接管，没有设置的方向照常左右滚动。
            if button == .thumbForward { EventPoster.press(.function(.tiltLeft))?() }
            if button == .thumbBackward { EventPoster.press(.function(.tiltRight))?() }
        }
    }

    private func press(_ button: MXButton) {
        let profile = settings[app: frontApp]
        if button == .gesture, profile.usesGestures {
            // 要等松开时才知道是点按还是手势。
            gesture = GestureTracker()
            held[button] = .some(nil)
            return
        }
        switch profile[button] {
        case .binding(let binding): held[button] = .some(EventPoster.press(binding))
        case .software(let action):
            held[button] = .some(nil)
            ActionRunner.run(action) { [weak self] in self?.problem = $0 }
        case .doubleTap(let modifiers):
            held[button] = .some(nil)
            EventPoster.doubleTap(modifiers)
        case nil: held[button] = .some(nil)
        }
    }

    private func release(_ button: MXButton) {
        if button == .gesture, let finished = gesture {
            gesture = nil
            if !finished.isFinished { perform(.gesture) }
        }
        if let action = held.removeValue(forKey: button) { action?() }
    }

    /// 断开或退出时必须松开，否则系统会以为按键一直按着。
    private func releaseAll() {
        gesture = nil
        held.keys.forEach(release)
    }

    // MARK: 把设置应用到鼠标

    /// 需要接管的操作。没有权限时不接管要发送按键的，保留鼠标原来的功能。
    private var wanted: Reporting {
        let profile = settings[app: frontApp]
        func isUsable(_ button: MXButton) -> Bool {
            guard let action = profile[button] else { return false }
            return canPostEvents || !action.needsAccessibility
        }
        var result = Reporting()
        for button in MXButton.physical where isUsable(button) { result.buttons[button] = .diverted }
        if MXButton.gestures.contains(where: isUsable) { result.buttons[.gesture] = .divertedWithMovement }
        // 代替没有设置的方向滚动也需要权限。
        result.thumbWheel = canPostEvents && profile.usesThumbWheel
        return result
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
            var actual = Reporting()
            for button in MXButton.physical {
                let state = try await mouse.reporting(button)
                if state != .native { actual.buttons[button] = state }
            }
            actual.thumbWheel = try await mouse.isThumbWheelDiverted()
            guard !Task.isCancelled else { return }
            reporting = actual
            needsSync = false
        }
        for button in MXButton.physical where !Task.isCancelled {
            let target = wanted.buttons[button]
            guard target != reporting.buttons[button] else { continue }
            if target == nil {
                if button == .gesture { gesture = nil }
                release(button)
            }
            try await mouse.setReporting(button, target ?? .native)
            reporting.buttons[button] = target
        }
        if !Task.isCancelled, wanted.thumbWheel != reporting.thumbWheel {
            let target = wanted.thumbWheel
            try await mouse.setThumbWheelDiverted(target)
            reporting.thumbWheel = target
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
            for button in reporting.buttons.keys { try? await mouse.setReporting(button, .native) }
            if reporting.thumbWheel { try? await mouse.setThumbWheelDiverted(false) }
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
        if action?.needsAccessibility == true { askForAccess() }
    }

    /// 四个方向对应系统里最常用的窗口操作。
    func useSuggestedGestures() {
        update {
            $0[app: selectedApp][.gestureUp] = .binding(.keyboard(.control, 0x52))
            $0[app: selectedApp][.gestureDown] = .binding(.keyboard(.control, 0x51))
            $0[app: selectedApp][.gestureLeft] = .binding(.keyboard(.control, 0x50))
            $0[app: selectedApp][.gestureRight] = .binding(.keyboard(.control, 0x4F))
        }
        askForAccess()
    }

    private func askForAccess() {
        guard !canPostEvents, !askedForAccess else { return }
        askedForAccess = true
        EventPoster.requestAccess()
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
        if showsGestures {
            model.settings[app: nil][.gestureLeft] = .binding(.keyboard(.control, 0x50))
            model.settings[app: nil][.gestureRight] = .binding(.keyboard(.control, 0x4F))
            model.settings[app: nil][.thumbForward] = .binding(.consumer(0xE9))
            model.settings[app: nil][.thumbBackward] = .binding(.consumer(0xEA))
        }
        model.settings.addApp(bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app")
        return model
    }
}
#endif
