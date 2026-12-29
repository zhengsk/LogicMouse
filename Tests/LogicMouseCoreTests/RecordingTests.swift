import Foundation
import Testing
@testable import LogicMouseCore

@Suite struct RecordingTests {
    /// 曾因媒体键无限递归而闪退。
    @Test func turnsEveryCatalogActionIntoAStep() {
        #expect(MacroStep(binding: .consumer(0xCD))?.kind == .consumer(0xCD))
        for action in ActionCatalog.categories.flatMap(\.actions) {
            if case .function = action.binding {
                #expect(MacroStep(binding: action.binding) == nil)
            } else {
                #expect(MacroStep(binding: action.binding)?.title == action.title)
            }
        }
    }

    @Test func recognizesModifierTaps() {
        var taps = ModifierTapDetector()
        #expect(taps.change(to: .option, at: 0) == nil)
        #expect(taps.change(to: [], at: 0.1) == .option)
        // 组合键不算。
        #expect(taps.change(to: .command, at: 1) == nil)
        taps.keyPressed()
        #expect(taps.change(to: [], at: 1.1) == nil)
        // 按太久不算。
        #expect(taps.change(to: .option, at: 2) == nil)
        #expect(taps.change(to: [], at: 3) == nil)
        // 两个修饰键一起按。
        #expect(taps.change(to: .command, at: 4) == nil)
        #expect(taps.change(to: [.command, .shift], at: 4.05) == nil)
        #expect(taps.change(to: .shift, at: 4.1) == nil)
        #expect(taps.change(to: [], at: 4.15) == [.command, .shift])
        // 单独按普通键之后仍能识别。
        taps.keyPressed()
        #expect(taps.change(to: .control, at: 5) == nil)
        #expect(taps.change(to: [], at: 5.1) == .control)
    }

    @Test func recognizesDoubleTaps() {
        var detector = DoubleTapDetector()
        let results = [(KeyModifiers.option, 0.0), (.option, 0.3), (.option, 0.5), (.command, 0.6), (.command, 2), (.command, 2.2)].map { detector.tap($0.0, at: $0.1) }
        #expect(results == [false, true, false, false, false, true])
    }

    @Test func compilesDoubleTapMacro() {
        let macro = Macro.doubleTap(.option, page: 6)
        #expect(macro.program == [0x43, 4, 0, 0x44, 4, 0, 0x40, 0, 80, 0x43, 4, 0, 0x44, 4, 0, 0xFF])
        #expect(macro.problem == nil)
        #expect(macro.summary == "⌥ → ⌥")
        #expect(macro.isEquivalent(to: .doubleTap(.option, page: 9)) && !macro.isEquivalent(to: .doubleTap(.command, page: 6)))
    }

    @Test func savesDoubleTapForMX() throws {
        var settings = MXSettings()
        settings[app: nil][.back] = .doubleTap(.option)
        #expect(try JSONDecoder().decode(MXSettings.self, from: JSONEncoder().encode(settings)) == settings)
        #expect(MXAction.doubleTap(.option).needsAccessibility)
    }
}
