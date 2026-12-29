import AppKit
import LogicMouseCore
import Observation

struct EditableProfile: Identifiable, Equatable {
    let number: Int
    var enabled: Bool
    var saved: OnboardProfile
    var draft: OnboardProfile
    /// 鼠标里的内容已损坏，这里显示的是出厂内容，写入后即修复。
    var isDamaged = false
    var id: Int { number }
    var isDirty: Bool { saved != draft }
}

extension EditableProfile {
    init(_ stored: StoredProfile) {
        self.init(number: stored.number, enabled: stored.enabled, saved: stored.profile, draft: stored.profile, isDamaged: stored.isDamaged)
    }
}

enum ConnectionState: Equatable {
    case searching, needsPermission, loading
    case ready(MouseInfo)
    case failed(String)
}

struct DPIStatus: Equatable {
    var stage: Int
    var value: Int
}

struct Notice: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let isError: Bool
}

@MainActor
@Observable
final class AppModel {
    private(set) var state: ConnectionState = .searching
    private(set) var profiles: [EditableProfile] = []
    private(set) var activeProfile = 0
    private(set) var isBusy = false
    private(set) var notice: Notice?
    private(set) var actions = SoftwareActionTable()
    private(set) var book = ProfileBook()
    private(set) var macros = MacroLibrary()
    /// 已保存在电脑上、还没写进鼠标的宏。
    private var pendingMacros: Set<Macro.ID> = []
    /// 鼠标此刻的 DPI；还没读到时为 nil。
    private(set) var dpi: DPIStatus?
    /// 鼠标内容与电脑上的副本不同时，副本的保存时间。处理之前不会自动改动鼠标。
    private(set) var mismatchedCopy: Date?

    /// 0 表示还没选过，首次读取后选中正在使用的配置。
    var selectedProfile = 0
    var layer = Layer.normal
    var selectedButton = 0
    /// 每次加一，菜单栏视图据此打开配置窗口。
    private(set) var windowRequests = 0

    @ObservationIgnored private let mouse = MouseDevice()
    @ObservationIgnored private let hotKeys = HotKeyCenter()
    @ObservationIgnored private var files = AppFiles()
    @ObservationIgnored private let overlay = OverlayPanel()
    @ObservationIgnored private var frontApp: String?
    /// 由本软件发起的切换，不弹提示。
    @ObservationIgnored private var expectedProfile: Int?
    /// 每套配置最后使用的 DPI 档位。
    @ObservationIgnored private var dpiStages: [Int: Int] = [:]
    @ObservationIgnored private var switching: Task<Void, Never>?
    @ObservationIgnored private var pressed: UInt16 = 0
    @ObservationIgnored private var windowVisible = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var isBlocked = false
    @ObservationIgnored private var autosave: Task<Void, Never>?

    var current: EditableProfile? { profiles.first { $0.number == selectedProfile } }
    var hasUnsavedChanges: Bool { !pendingMacros.isEmpty || profiles.contains(where: \.isDirty) }

    // MARK: 启动与连接

    func start() {
        guard !started else { return }
        started = true
        actions = files.loadActions()
        book = files.loadBook()
        macros = files.loadMacros()
        observeSystem()
        hotKeys.onTrigger = { [weak self] trigger in
            guard let action = self?.actions.action(for: trigger.binding) else { return }
            ActionRunner.run(action) { self?.show($0, isError: true) }
        }
        hotKeys.register(actions.entries.map(\.trigger))
        Task { await connect() }
    }

    private func connect() async {
        if !MouseDevice.hasPermission {
            state = .needsPermission
            MouseDevice.requestPermission()
            while !MouseDevice.hasPermission { try? await Task.sleep(for: .seconds(1)) }
        }
        state = .searching
        do {
            for await event in try await mouse.start() { await handle(event) }
        } catch MouseError.notPermitted {
            state = .needsPermission
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func handle(_ event: MouseEvent) async {
        switch event {
        case .connected: await reload()
        case .disconnected:
            state = .searching
            profiles = []
            dpi = nil
        case .profileChanged(let number):
            if number != expectedProfile { await syncFromMouse() }
        case .dpiStageChanged(let stage):
            if stage != dpi?.stage { await syncFromMouse() }
        case .buttons(let mask):
            let newlyPressed = mask & ~pressed
            // 左右键之外的按键可能改变 DPI 或配置，按下和松开后都重新读取。
            let mayChangeState = (mask ^ pressed) & ~0b11 != 0
            pressed = mask
            selectPressedButton(newlyPressed)
            if mayChangeState { await syncFromMouse() }
        }
    }

    /// 读取鼠标自己改变的状态（按了 DPI 键或配置切换键），有变化就提示。
    private func syncFromMouse() async {
        guard case .ready = state, expectedProfile == nil,
              let number = try? await mouse.activeProfile(), let now = try? await mouse.currentDPI(),
              expectedProfile == nil else { return }
        let next = DPIStatus(stage: now.stage, value: now.dpi)
        let previous = dpi
        let profileChanged = number != activeProfile
        activeProfile = number
        dpi = next
        guard book.showsOverlay else { return }
        if profileChanged {
            overlay.show(title: book.name(of: number), detail: "\(next.value) DPI")
        } else if let previous, previous != next {
            overlay.show(title: "\(next.value) DPI", detail: String(localized: "第 \(next.stage + 1) 档"))
        }
    }

    private func refreshDPI() async {
        guard let now = try? await mouse.currentDPI() else { return }
        dpi = DPIStatus(stage: now.stage, value: now.dpi)
    }

    func selectDPIStage(_ stage: Int) async {
        await perform(success: nil) {
            try await self.mouse.setDPIStage(stage)
            await self.refreshDPI()
        }
    }

    func reload() async {
        state = .loading
        do {
            let info = try await mouse.identify()
            if try await !mouse.isOnboardMode() { try await mouse.enableOnboardMode() }
            activeProfile = try await mouse.activeProfile()
            let stored = try await mouse.readProfiles()
            if !files.hasOriginalBackup(serial: info.serial) {
                try files.saveOriginalBackup(await mouse.makeBackup(), serial: info.serial)
            }
            profiles = stored.map(EditableProfile.init)
            let copy = files.loadCopy()
            mismatchedCopy = copy.flatMap { $0.profiles == stored ? nil : $0.backup.date }
            if current == nil { selectedProfile = activeProfile }
            state = .ready(info)
            if mismatchedCopy == nil {
                await syncMacros()
                if copy == nil { await updateCopy() }
            }
            await updateReporting()
            await refreshDPI()
            switchForFrontApp()
        } catch MouseError.blockedBySystem {
            // 锁屏期间读不到，保持“正在读取”，稍后重试。
            Task {
                try? await Task.sleep(for: .seconds(2))
                if state == .loading { await reload() }
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: 设置副本

    /// 鼠标内容变化后更新电脑上的副本。有损坏的配置时不更新，副本必须完整。
    private func updateCopy() async {
        guard mismatchedCopy == nil, !profiles.contains(where: \.isDamaged), let backup = try? await mouse.makeBackup(profilesOnly: true) else { return }
        try? files.saveCopy(backup)
    }

    /// 把电脑上保存的设置写进鼠标。覆盖之前先备份鼠标现有内容。
    func applyCopy() async {
        guard let copy = files.loadCopy()?.backup else { return }
        await perform(success: nil) {
            try self.files.saveSafetyBackup(await self.mouse.makeBackup())
            try await self.rememberDPI()
            try await self.mouse.restore(copy)
            try await self.load(self.book.defaultProfile ?? self.activeProfile, afterWrite: true)
        }
        guard notice?.isError != true else { return }
        await reload()
        show(String(localized: "已把保存的设置写进鼠标"), isError: false)
    }

    /// 保留鼠标现有内容，并以它作为新的副本。
    func keepMouseContents() async {
        mismatchedCopy = nil
        await syncMacros()
        await updateCopy()
        switchForFrontApp()
    }

    /// 用出厂内容修复损坏的配置。
    func repair(_ number: Int) async {
        guard let profile = profiles.first(where: { $0.number == number }) else { return }
        await perform(success: String(localized: "已修复“\(book.name(of: number))”")) {
            try await self.mouse.write(profile.draft, number: number)
            self.markSaved(profile)
            await self.updateCopy()
        }
    }

    private func markSaved(_ profile: EditableProfile) {
        // 等待期间鼠标可能被拔掉、列表已清空，所以按编号重新查找。
        guard let i = profiles.firstIndex(where: { $0.number == profile.number }) else { return }
        profiles[i].saved = profile.draft
        profiles[i].isDamaged = false
    }

    // MARK: 按一下鼠标按键即可选中

    func setWindowVisible(_ visible: Bool) {
        windowVisible = visible
        Task { await updateReporting() }
    }

    private func updateReporting() async {
        guard case .ready = state else { return }
        try? await mouse.setButtonReporting(windowVisible)
    }

    private func selectPressedButton(_ mask: UInt16) {
        // 左右键要用来操作界面，不参与选中。
        guard windowVisible, NSApp.isActive else { return }
        let buttons = PhysicalButton.buttons(for: layer)
        if let hit = buttons.first(where: { $0.index > 1 && mask & (1 << $0.index) != 0 }) { selectedButton = hit.index }
    }

    func setLayer(_ newLayer: Layer) {
        layer = newLayer
        if !PhysicalButton.buttons(for: newLayer).contains(where: { $0.index == selectedButton }) { selectedButton = 0 }
    }

    // MARK: 编辑

    func edit(_ change: (inout OnboardProfile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.number == selectedProfile }) else { return }
        change(&profiles[i].draft)
        if profiles[i].isDirty { scheduleAutosave() }
    }

    /// 停止修改 1 秒后自动写入，把连续的调整合并成一次闪存擦写。
    private func scheduleAutosave() {
        autosave?.cancel()
        autosave = Task {
            try? await Task.sleep(for: .seconds(1))
            while isBusy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            await save()
            // 锁屏时写不进去，等系统放行。
            while hasUnsavedChanges, isBlocked, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { await save() }
            }
        }
    }

    /// 退出前写完尚未写入的更改。
    func flush() async {
        autosave?.cancel()
        while isBusy { try? await Task.sleep(for: .milliseconds(100)) }
        if hasUnsavedChanges { await save() }
        // 退出后不再自动切换，让鼠标停在默认配置上。
        if !book.rules.isEmpty, let home = book.defaultProfile, home != activeProfile {
            try? await load(home)
        }
    }

    var needsFlush: Bool { hasUnsavedChanges || isBusy || !book.rules.isEmpty }

    func bind(_ binding: ButtonBinding) {
        edit { $0[layer, selectedButton] = binding }
    }

    /// 把动作拖到示意图的某个按键上。
    func bind(_ binding: ButtonBinding, to button: Int) {
        selectedButton = button
        bind(binding)
    }

    func bind(_ action: SoftwareAction) {
        guard let trigger = actions.assign(action, inUse: bindingsInUse) else {
            show(String(localized: "可用的触发键已用完，请先清理一些“打开/运行”动作。"), isError: true)
            return
        }
        bind(trigger.binding)
    }

    private var bindingsInUse: Set<ButtonBinding> {
        Set(profiles.flatMap { $0.saved.allBindings + $0.draft.allBindings })
    }

    func title(for binding: ButtonBinding) -> String {
        actions.action(for: binding)?.title ?? macros.macro(for: binding)?.name ?? ActionCatalog.title(for: binding)
    }

    func symbol(for binding: ButtonBinding) -> String {
        actions.action(for: binding)?.symbol ?? ActionCatalog.symbol(for: binding)
    }

    // MARK: 宏

    /// 为新宏预留一个存储位置；保存之前不会写入任何内容。
    func newMacro(_ template: MacroTemplate?) -> Macro? {
        guard let page = macros.freePage(avoiding: bindingsInUse) else {
            show(String(localized: "鼠标最多保存 \(MacroLibrary.pages.count) 个宏，请先删除不用的。"), isError: true)
            return nil
        }
        return template?.macro(page: page) ?? Macro(name: "", page: page)
    }

    /// 保存宏。`bind` 为 true 时同时设到选中的按键上。
    func save(_ macro: Macro, bind shouldBind: Bool) {
        var macro = macro
        macro.name = macro.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if macro.name.isEmpty { macro.name = String(localized: "宏 \(macro.page - MacroLibrary.pages.lowerBound + 1)") }
        do { try updateMacros { $0.save(macro) } } catch { return show(error.localizedDescription, isError: true) }
        pendingMacros.insert(macro.id)
        if shouldBind { bind(macro.binding) }
        scheduleAutosave()
    }

    /// 鼠标的快捷键只能按一下，双击要用宏来实现。已有相同的宏时直接使用。
    func bindDoubleTap(_ modifiers: KeyModifiers) {
        if let existing = macros.macros.first(where: { $0.isEquivalent(to: .doubleTap(modifiers, page: $0.page)) }) { return bind(existing.binding) }
        guard let page = newMacro(nil)?.page else { return }
        save(.doubleTap(modifiers, page: page), bind: true)
    }

    /// 使用这个宏的按键数量，包括所有配置和 G-Shift 层。
    func useCount(of macro: Macro) -> Int {
        profiles.reduce(0) { $0 + $1.draft.allBindings.count { $0 == macro.binding } }
    }

    /// 删除宏，并让用到它的按键恢复默认动作。
    func delete(_ macro: Macro) {
        do { try updateMacros { $0.remove(macro.id) } } catch { return show(error.localizedDescription, isError: true) }
        pendingMacros.remove(macro.id)
        for i in profiles.indices {
            for layer in Layer.allCases {
                for button in PhysicalButton.g502X where profiles[i].draft[layer, button.index] == macro.binding {
                    profiles[i].draft[layer, button.index] = button.factoryBinding(in: layer)
                }
            }
        }
        if hasUnsavedChanges { scheduleAutosave() }
    }

    private func updateMacros(_ change: (inout MacroLibrary) -> Void) throws {
        var next = macros
        change(&next)
        try files.saveMacros(next)
        macros = next
    }

    /// 连接后核对鼠标里的宏，补写缺失或不一致的；内容相同时不会写入。
    private func syncMacros() async {
        for macro in macros.macros {
            do { try await mouse.write(macro) } catch { pendingMacros.insert(macro.id) }
        }
        if !pendingMacros.isEmpty { scheduleAutosave() }
    }

    // MARK: 写入鼠标

    func save() async {
        await perform(success: String(localized: "已写入鼠标")) {
            // 先存动作表再写鼠标：中途失败时，鼠标发出的触发键仍能找到对应动作。
            try self.applyActions()
            try await self.rememberDPI()
            // 宏先于按键写入，按键不会指向还不存在的宏。
            for macro in self.macros.macros where self.pendingMacros.contains(macro.id) {
                try await self.mouse.write(macro)
                if self.macros.macro(for: macro.binding) == macro { self.pendingMacros.remove(macro.id) }
            }
            for profile in self.profiles where profile.isDirty {
                try await self.mouse.write(profile.draft, number: profile.number)
                self.markSaved(profile)
            }
            // 重新激活，让鼠标加载新内容。
            try await self.load(self.activeProfile, afterWrite: true)
            if self.mismatchedCopy == nil { self.actions.prune(keeping: self.bindingsInUse) }
            try self.applyActions()
            await self.updateCopy()
        }
    }

    private func applyActions() throws {
        try files.saveActions(actions)
        hotKeys.register(actions.entries.map(\.trigger))
    }

    /// 手动选用一套配置。有应用规则时，它同时成为其他应用的默认配置。
    func activate(_ number: Int) async {
        await perform(success: String(localized: "已切换到“\(book.name(of: number))”")) {
            if self.profiles.contains(where: { $0.number == number && $0.isDamaged }) {
                throw MouseError.invalidProfile(String(localized: "“\(self.book.name(of: number))”的内容已损坏，请先修复。"))
            }
            if !self.book.rules.isEmpty { try self.updateBook { $0.defaultProfile = number } }
            try await self.enable(number)
            try await self.load(number)
            await self.updateCopy()
        }
    }

    /// 让鼠标载入一套配置。载入会把 DPI 重置为默认档，所以恢复这套配置上次使用的档位。
    /// 写入内存也会重置 DPI，因此写过之后调用时要先用 `rememberDPI` 记下档位，并传入 `afterWrite: true`。
    private func load(_ number: Int, afterWrite: Bool = false) async throws {
        if !afterWrite { try await rememberDPI() }
        expectedProfile = number
        defer { expectedProfile = nil }
        try await mouse.activate(profile: number)
        activeProfile = number
        if let stage = dpiStages[number] { try await mouse.setDPIStage(stage) }
        await refreshDPI()
    }

    /// 启用或停用一套配置。这会改写目录，所以之后重新载入当前配置并恢复 DPI。
    private func enable(_ number: Int, _ enabled: Bool = true) async throws {
        guard profiles.contains(where: { $0.number == number && $0.enabled != enabled }) else { return }
        try await rememberDPI()
        try await mouse.setProfile(number, enabled: enabled)
        if let i = profiles.firstIndex(where: { $0.number == number }) { profiles[i].enabled = enabled }
        try await load(activeProfile, afterWrite: true)
    }

    private func rememberDPI() async throws {
        dpiStages[try await mouse.activeProfile()] = try await mouse.currentDPI().stage
    }

    // MARK: 按应用切换

    private func observeSystem() {
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontAppChanged(to: id) }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.switchForFrontApp() }
        }
    }

    private func frontAppChanged(to bundleID: String?) {
        // 打开本软件调整设置时，保持原来应用的配置，方便对照。
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        frontApp = bundleID
        switchForFrontApp()
    }

    private func switchForFrontApp() {
        // 未启用或已损坏的配置无法载入。
        guard case .ready = state, mismatchedCopy == nil, let target = book.target(for: frontApp),
              profiles.contains(where: { $0.number == target && $0.enabled && !$0.isDamaged }) else { return }
        switching?.cancel()
        guard target != activeProfile else { return }
        switching = Task {
            // 连续切换应用时只执行最后一次。
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            do {
                try await load(target)
            } catch MouseError.blockedBySystem {
                // 解锁通知会再触发一次。
            } catch {
                show(String(localized: "自动切换配置失败：\(error.localizedDescription)"), isError: true)
            }
        }
    }

    /// 为应用新建一套配置：占用一套空闲的，内容从当前配置复制。
    func addProfile(for app: AppRule) async {
        guard let free = profiles.first(where: { !$0.enabled && $0.number != activeProfile && book.rules(for: $0.number).isEmpty }),
              let source = profiles.first(where: { $0.number == book.defaultProfile ?? activeProfile }) else {
            show(String(localized: "5 套配置都已使用。可以先选中一套，再把“\(app.name)”添加进去。"), isError: true)
            return
        }
        var rule = app
        rule.profile = free.number
        await assign(rule)
        guard notice?.isError != true else { return }
        try? updateBook { $0.rename(free.number, to: app.name) }
        selectedProfile = free.number
        edit { $0 = source.draft }
    }

    func assign(_ rule: AppRule) async {
        await perform(success: String(localized: "切换到“\(rule.name)”时会使用这套配置")) {
            // 未启用的配置无法被选用。
            try await self.enable(rule.profile)
            try self.updateBook {
                if $0.defaultProfile == nil || $0.rules.isEmpty { $0.defaultProfile = self.activeProfile }
                $0.assign(rule)
            }
            await self.updateCopy()
            self.switchForFrontApp()
        }
    }

    func removeRule(_ bundleID: String) async {
        let home = book.defaultProfile
        do { try updateBook { $0.removeRule(bundleID) } } catch { return show(error.localizedDescription, isError: true) }
        if book.rules.isEmpty, let home, home != activeProfile { await activate(home) } else { switchForFrontApp() }
    }

    func rename(_ number: Int, to name: String) {
        do { try updateBook { $0.rename(number, to: name) } } catch { show(error.localizedDescription, isError: true) }
    }

    func setShowsOverlay(_ shows: Bool) {
        do { try updateBook { $0.showsOverlay = shows } } catch { show(error.localizedDescription, isError: true) }
    }

    private func updateBook(_ change: (inout ProfileBook) -> Void) throws {
        var next = book
        change(&next)
        try files.saveBook(next)
        book = next
    }

    func copySettings(from source: Int, to target: Int) {
        guard let from = profiles.first(where: { $0.number == source }) else { return }
        selectedProfile = target
        edit { $0 = from.draft }
    }

    func resetToFactory(_ number: Int) async {
        selectedProfile = number
        do {
            let factory = try await mouse.factoryProfile()
            guard selectedProfile == number else { return }
            edit { $0 = factory }
        } catch { show(error.localizedDescription, isError: true) }
    }

    /// 正在使用、分配给应用或作为默认的配置不能停用。
    func canDisable(_ number: Int) -> Bool {
        number != activeProfile && book.rules(for: number).isEmpty
            && (book.rules.isEmpty || number != book.defaultProfile)
    }

    func setEnabled(_ enabled: Bool, profile number: Int) async {
        guard enabled || canDisable(number) else { return }
        await perform(success: nil) {
            try await self.enable(number, enabled)
            await self.updateCopy()
        }
    }

    func exportBackup(to url: URL) async {
        await perform(success: String(localized: "备份已保存")) {
            var backup = try await self.mouse.makeBackup()
            backup.macros = self.macros
            try backup.save(to: url)
        }
    }

    func restoreBackup(from url: URL) async {
        await perform(success: nil) {
            let backup = try MouseBackup.load(from: url)
            try await self.rememberDPI()
            try await self.mouse.restore(backup)
            try self.updateMacros {
                // 没有记录宏的备份：只移除存储位置被它覆盖的宏。
                if let saved = backup.macros { $0 = saved } else { $0.remove(pages: Set(backup.sectors.keys)) }
            }
            self.pendingMacros = []
            // 主动还原的内容就是新的设置。
            self.mismatchedCopy = nil
            await self.updateCopy()
            try await self.load(self.mouse.activeProfile(), afterWrite: true)
        }
        if notice?.isError != true {
            await reload()
            show(String(localized: "已从备份还原"), isError: false)
        }
    }

    var originalBackupURL: URL? {
        guard case .ready(let info) = state else { return nil }
        return files.originalBackup(serial: info.serial)
    }

    private func perform(success: String?, _ work: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        isBlocked = false
        defer { isBusy = false }
        do {
            try await work()
            if let success { show(success, isError: false) }
        } catch {
            isBlocked = (error as? MouseError) == .blockedBySystem
            show(error.localizedDescription, isError: true)
        }
    }

    private func show(_ text: String, isError: Bool) {
        let new = Notice(text: text, isError: isError)
        notice = new
        Task {
            try? await Task.sleep(for: .seconds(isError ? 8 : 3))
            if notice == new { notice = nil }
        }
    }

    func requestWindow() { windowRequests += 1 }
}

#if DEBUG
extension AppModel {
    static func demoDisconnected() -> AppModel {
        let model = AppModel()
        model.started = true
        return model
    }

    /// 不连接鼠标的示例数据，用于截图和检查界面。
    static func demo(_ backup: MouseBackup, damaged: Bool = false) throws -> AppModel {
        let model = AppModel()
        model.started = true
        model.files.folder = URL.temporaryDirectory.appending(path: "LogicMouse-demo", directoryHint: .isDirectory)
        model.state = .ready(MouseInfo(name: "G502 X", dpiRange: 100...25600, dpiStep: 50, reportIntervals: [1, 2, 4, 8],
                                       sectorCount: 16, profileLimit: 5))
        let stored = try backup.profiles()
        model.profiles = stored.map(EditableProfile.init)
        model.profiles[4].isDamaged = damaged
        model.activeProfile = 2
        model.selectedProfile = 2
        model.selectedButton = 5
        model.dpi = .init(stage: 2, value: 1600)
        model.book.defaultProfile = 2
        model.book.assign(.init(bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app", profile: 3))
        model.book.rename(3, to: String(localized: "浏览器"))
        for (index, template) in MacroTemplate.all.enumerated() { model.macros.save(template.macro(page: UInt8(6 + index))) }
        model.profiles[1].draft[.normal, 8] = model.macros.macros[0].binding
        model.profiles[1].saved = model.profiles[1].draft
        return model
    }
}
#endif
