import Foundation
import Testing
@testable import LogicMouseCore

/// 从真实 G502 X 读出的配置（G HUB 写入的第 2 套）。
private func realSector() -> [UInt8] {
    var s = [UInt8](repeating: 0xFF, count: 255)
    func put(_ offset: Int, _ bytes: [UInt8]) { s.replaceSubrange(offset..<offset + bytes.count, with: bytes) }
    put(0x00, [0x01, 0x02, 0x00, 0x20, 0x03, 0xB0, 0x04, 0x40, 0x06, 0x60, 0x09, 0x80, 0x0C])
    put(0x11, [0x00])
    put(0x20, [0x80, 1, 0, 1, 0x80, 1, 0, 2, 0x80, 1, 0, 4, 0x80, 1, 0, 8,
               0x90, 0x0B, 0, 0, 0x80, 1, 0, 0x10, 0x90, 1, 0, 0, 0x90, 2, 0, 0,
               0x90, 0x0A, 0, 0, 0x90, 3, 0, 0, 0x90, 4, 0, 0, 0x90, 0x10, 0, 0, 0x90, 0x11, 0, 0])
    put(0x60, [0x80, 1, 0, 1, 0x80, 1, 0, 2, 0x80, 2, 1, 0x17, 0x80, 1, 0, 8,
               0xFF, 0xFF, 0xFF, 0xFF, 0x80, 1, 0, 0x10, 0x80, 2, 3, 0x2B, 0x80, 2, 1, 0x2B,
               0x80, 2, 1, 0x27, 0x80, 2, 1, 0x1D, 0x80, 2, 1, 0x1B, 0x80, 3, 0, 0xEA, 0x80, 3, 0, 0xE9])
    put(0xD0, [0x04, 0, 0, 0, 0, 0, 0, 0x40, 1, 0, 0x1F, 0x04, 0, 0, 0, 0,
               0, 0, 0x40, 1, 0, 0x1F, 0])
    put(0xFD, [0xA0, 0x96])
    return s
}

@Suite struct ProfileTests {
    @Test func checksumMatchesHardware() {
        #expect(CRC16.checksum("123456789".utf8) == 0x29B1)
        #expect(CRC16.isValid(realSector()))
    }

    @Test func decodesRealProfile() throws {
        let p = try #require(OnboardProfile(sector: realSector()))
        #expect(p.reportInterval == 1)
        #expect((0..<5).map { p[dpiStage: $0] } == [800, 1200, 1600, 2400, 3200])
        #expect(p.defaultDPIIndex == 2)
        #expect(p[.normal, 4] == .function(.gShift))
        #expect(p[.gShift, 2] == .keyboard(.control, 0x17))
        #expect(p[.gShift, 12] == .consumer(0x00E9))
        #expect(p[.gShift, 4] == .unset)
        #expect(p.hasLeftClick)
    }

    @Test func editOnlyTouchesItsOwnBytes() throws {
        let original = realSector()
        var p = try #require(OnboardProfile(sector: original))
        p[.gShift, 9] = .keyboard(.command, 0x1D)
        let changed = zip(original, p.sector).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        #expect(changed.filter { $0 < 253 } == [0x60 + 9 * 4 + 2])
        #expect(CRC16.isValid(p.sector))
        p[.gShift, 9] = .keyboard(.control, 0x1D)
        #expect(p.sector == original)
    }

    @Test func rejectsCorruptSector() {
        var s = realSector()
        s[0x20] ^= 1
        #expect(OnboardProfile(sector: s) == nil)
    }

    @Test func detectsMissingLeftClick() throws {
        var p = try #require(OnboardProfile(sector: realSector()))
        p[.normal, 0] = .unset
        #expect(!p.hasLeftClick)
    }

    @Test(arguments: [[0x10, 0x06, 0x00, 0x10], [0x90, 0x7F, 0, 0], [0x90, 0x03, 0, 1], [0xFF, 0xFF, 0, 0]] as [[UInt8]])
    func unknownBindingsRoundTrip(bytes: [UInt8]) {
        #expect(ButtonBinding(bytes: bytes) == .unknown(bytes))
        #expect(ButtonBinding(bytes: bytes).bytes == bytes)
    }

    @Test func everyCatalogActionRoundTrips() {
        let actions = ActionCatalog.categories.flatMap(\.actions)
        for a in actions { #expect(ButtonBinding(bytes: a.binding.bytes) == a.binding) }
        #expect(Set(actions.map(\.binding)).count == actions.count)
    }

    @Test func searchMatchesTitleAndShortcut() {
        #expect(ActionCatalog.search(" 桌面 ").flatMap(\.actions).map(\.title) == ["左边的桌面", "右边的桌面", "显示桌面"])
        #expect(ActionCatalog.search("⌘c").flatMap(\.actions).map(\.title) == ["复制"])
        #expect(ActionCatalog.search("没有这个").isEmpty)
        #expect(ActionCatalog.search("") == ActionCatalog.categories)
    }

    @Test func directoryParsingAndToggle() {
        var raw = [UInt8](repeating: 0xFF, count: 255)
        raw.replaceSubrange(0..<12, with: [0, 1, 1, 0xFF, 0, 2, 0, 0xFF, 0xFF, 0xFF, 0, 0])
        var d = ProfileDirectory(sector: CRC16.sealed(raw))
        #expect(d.entries(limit: 5).map(\.enabled) == [true, false])
        d.setEnabled(true, at: 1)
        #expect(d.entries(limit: 5).map(\.enabled) == [true, true])
        #expect(CRC16.isValid(d.raw))
    }
}

@Suite struct SoftwareActionTests {
    @Test func triggersAreReusedAndRecycled() throws {
        var table = SoftwareActionTable()
        let first = table.assign(.openURL("https://a.test"), inUse: [])
        let a = try #require(first)
        let again = table.assign(.openURL("https://a.test"), inUse: [a.binding])
        #expect(again == a)
        let second = table.assign(.shell("date"), inUse: [a.binding])
        let b = try #require(second)
        #expect(a != b)
        table.prune(keeping: [b.binding])
        #expect(table.action(for: a.binding) == nil)
        #expect(table.action(for: b.binding) == .shell("date"))
    }

    @Test func exhaustedPoolReturnsNil() {
        var table = SoftwareActionTable()
        let trigger = table.assign(.shell("x"), inUse: Set(Trigger.pool.map(\.binding)))
        #expect(trigger == nil)
    }

    @Test func triggersDoNotCollideWithCatalog() {
        for t in Trigger.pool { #expect(ActionCatalog.action(for: t.binding) == nil) }
    }
}

@Suite struct ProfileBookTests {
    private func rule(_ id: String, _ profile: Int) -> AppRule { .init(bundleID: id, name: id, path: "/" + id, profile: profile) }

    @Test func noRulesMeansNoSwitching() {
        var book = ProfileBook()
        book.defaultProfile = 1
        #expect(book.target(for: "safari") == nil)
    }

    @Test func fallsBackToDefaultProfile() {
        var book = ProfileBook()
        book.defaultProfile = 1
        book.assign(rule("safari", 3))
        #expect(book.target(for: "safari") == 3)
        #expect(book.target(for: "xcode") == 1)
        #expect(book.target(for: nil) == 1)
    }

    @Test func reassigningMovesTheApp() {
        var book = ProfileBook()
        book.assign(rule("safari", 3))
        book.assign(rule("safari", 4))
        #expect(book.rules(for: 3).isEmpty)
        #expect(book.rules(for: 4).count == 1)
        book.removeRule("safari")
        #expect(book.rules.isEmpty)
    }

    @Test func blankNameRestoresDefaultName() {
        var book = ProfileBook()
        book.rename(2, to: " 剪辑 ")
        #expect(book.name(of: 2) == "剪辑")
        book.rename(2, to: "  ")
        #expect(book.name(of: 2) == "配置 2")
    }

    @Test func factoryBindingsMatchRealFactoryProfile() throws {
        // 真机只读区读出的普通层内容。
        let rom: [UInt8] = [0x80, 1, 0, 1, 0x80, 1, 0, 2, 0x80, 1, 0, 4, 0x80, 1, 0, 8, 0x90, 7, 0, 0, 0x80, 1, 0, 0x10,
                            0x90, 1, 0, 0, 0x90, 2, 0, 0, 0x90, 0x0A, 0, 0, 0x90, 3, 0, 0, 0x90, 4, 0, 0]
        for button in PhysicalButton.normalLayer {
            #expect(button.factoryBinding(in: .normal).bytes == Array(rom[button.index * 4..<button.index * 4 + 4]))
        }
    }
}

@Suite struct MacroTests {
    private let copyPaste = [MacroStep(.key(.command, 0x06)), MacroStep(.key(.command, 0x19))]

    @Test func compilesOnce() {
        let macro = Macro(name: "", page: 6, gap: 30, steps: copyPaste)
        #expect(macro.program == [0x43, 8, 6, 0x44, 8, 6, 0x40, 0, 30, 0x43, 8, 0x19, 0x44, 8, 0x19, 0xFF])
    }

    @Test func repeatingMacroAlwaysPausesBeforeLooping() {
        let macro = Macro(name: "", page: 6, mode: .whileHeld, gap: 0, steps: [MacroStep(.click([], 1))])
        #expect(macro.program == [0x41, 0, 1, 0x42, 0, 1, 0x40, 0, 10, 0x02, 0xFF])
    }

    @Test func explicitDelayReplacesGapAndIsBigEndian() {
        let macro = Macro(name: "", page: 6, gap: 30, steps: [copyPaste[0], MacroStep(.delay(1000)), copyPaste[1]])
        #expect(macro.program == [0x43, 8, 6, 0x44, 8, 6, 0x40, 0x03, 0xE8, 0x43, 8, 0x19, 0x44, 8, 0x19, 0xFF])
    }

    @Test func modifierIsReleasedAfterClick() {
        let macro = Macro(name: "", page: 6, steps: [MacroStep(.click(.command, 1))])
        #expect(macro.program == [0x43, 8, 0, 0x41, 0, 1, 0x42, 0, 1, 0x44, 8, 0, 0xFF])
    }

    @Test func sectorIsSealedAndLimited() throws {
        let sector = try Macro(name: "", page: 6, steps: copyPaste).sector()
        #expect(sector.count == 255 && CRC16.isValid(sector))
        #expect(throws: MouseError.self) { try Macro(name: "", page: 6, steps: []).sector() }
        #expect(throws: MouseError.self) { try Macro(name: "", page: 6, steps: [MacroStep(.delay(5))]).sector() }
        let long = Array(repeating: copyPaste[0], count: 60)
        #expect(throws: MouseError.self) { try Macro(name: "", page: 6, steps: long).sector() }
    }

    @Test func bindingRoundTrips() {
        let macro = Macro(name: "", page: 9)
        #expect(macro.binding.bytes == [0, 9, 0, 0])
        #expect(ButtonBinding(bytes: [0, 9, 0, 0]) == macro.binding)
        #expect(ButtonBinding(bytes: [0, 0, 0, 0]) == .unknown([0, 0, 0, 0]))
    }

    @Test func libraryAllocatesTenPages() throws {
        var library = MacroLibrary()
        for _ in 0..<10 { library.save(Macro(name: "", page: try #require(library.freePage()))) }
        #expect(library.freePage() == nil)
        #expect(Set(library.macros.map(\.page)) == Set(6...15))
        library.remove(library.macros[3].id)
        #expect(library.freePage() == 9)
    }

    @Test func foreignMacroPagesAreNotReused() {
        #expect(MacroLibrary().freePage(avoiding: [.macro(page: 6, offset: 0x20), .leftClick]) == 7)
    }

    @Test func durationCountsGapsAndDelays() {
        let macro = Macro(name: "", page: 6, gap: 30, steps: [copyPaste[0], copyPaste[1], MacroStep(.delay(100)), copyPaste[0]])
        #expect(macro.duration == 130)
        #expect(macro.summary == "⌘C → ⌘V → ⌘C")
    }

    @Test func templatesFitAndLibrarySurvivesBackup() throws {
        var library = MacroLibrary()
        for template in MacroTemplate.all { library.save(template.macro(page: try #require(library.freePage()))) }
        for macro in library.macros { #expect(macro.problem == nil) }
        var backup = MouseBackup(device: "G502 X", date: .now, sectors: [:])
        backup.macros = library
        #expect(try JSONDecoder().decode(MouseBackup.self, from: JSONEncoder().encode(backup)).macros == library)
    }

    @Test func textBecomesKeys() throws {
        let steps = try #require(MacroText.steps(for: "Hi 1!"))
        #expect(steps.map(\.kind) == [.key(.shift, 0x0B), .key([], 0x0C), .key([], 0x2C), .key([], 0x1E), .key(.shift, 0x1E)])
        #expect(MacroText.steps(for: "你好") == nil)
        for scalar in 0x20...0x7E { #expect(MacroText.steps(for: String(UnicodeScalar(UInt8(scalar)))) != nil) }
    }
}
