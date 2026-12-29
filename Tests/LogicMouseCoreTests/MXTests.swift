import Foundation
import Testing
@testable import LogicMouseCore

@Suite struct MXTests {
    @Test func decodesPressedButtons() {
        #expect(MXMouse.pressedButtons([0, 0x53, 0, 0xC3, 0, 0, 0, 0]) == [.back, .gesture])
        #expect(MXMouse.pressedButtons([UInt8](repeating: 0, count: 16)).isEmpty)
        // 不认识的按键忽略。
        #expect(MXMouse.pressedButtons([0, 0xD7, 0, 0x52, 0, 0, 0, 0]) == [.middle])
    }

    /// 真实 MX Master 3 和 G502 X 的回复。
    @Test func decodesDPIRange() throws {
        let mx = try #require(DPIRange(reply: [0, 0, 0xC8, 0xE0, 0x32, 0x0F, 0xA0] + [UInt8](repeating: 0, count: 9)))
        #expect(mx.range == 200...4000 && mx.step == 50)
        let g502 = try #require(DPIRange(reply: [0, 0, 0x64, 0xE0, 0x32, 0x64, 0] + [UInt8](repeating: 0, count: 9)))
        #expect(g502.range == 100...25600 && g502.step == 50)
        #expect(DPIRange(reply: [UInt8](repeating: 0, count: 16)) == nil)
    }

    @Test func appProfilesFallBackToBase() {
        var settings = MXSettings()
        settings[app: nil][.gesture] = .binding(.keyboard(.control, 0x52))
        settings[app: nil].dpi = 1200
        settings.addApp(bundleID: "a", name: "A", path: "/A.app")
        #expect(settings[app: "a"][.gesture] == .binding(.keyboard(.control, 0x52)))
        #expect(settings.dpi(for: "a") == 1200)

        settings[app: "a"][.gesture] = nil
        settings[app: "a"].dpi = 800
        #expect(settings[app: "other"][.gesture] != nil)
        #expect(settings.dpi(for: "a") == 800 && settings.dpi(for: "other") == 1200)

        settings.addApp(bundleID: "a", name: "A", path: "/A.app")
        #expect(settings[app: "a"][.gesture] == nil, "重复添加不能覆盖已有设置")
        settings.removeApp("a")
        #expect(settings[app: "a"][.gesture] != nil)
    }

    @Test func settingsSurviveSaving() throws {
        var settings = MXSettings()
        settings[app: nil][.back] = .software(.openURL("https://example.com"))
        settings[app: nil][.middle] = .binding(.unset)
        settings.addApp(bundleID: "a", name: "A", path: "/A.app")
        settings[app: "a"][.forward] = .binding(.consumer(0xE9))
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(MXSettings.self, from: data) == settings)
    }

    @Test func offersOnlyActionsSoftwareCanPerform() {
        let bindings = ActionCatalog.softwareCategories.flatMap(\.actions).map(\.binding)
        #expect(!bindings.contains(.function(.gShift)) && !bindings.contains(.function(.dpiUp)) && !bindings.contains(.function(.profileCycle)))
        #expect(bindings.contains(.function(.scrollUp)) && bindings.contains(.consumer(0xCD)) && bindings.contains(.mouse(1)))
    }
}

@Suite struct MXGestureTests {
    @Test func recognizesEachDirectionOnce() {
        for (dx, dy, expected) in [(20, 3, MXButton.gestureRight), (-20, 3, .gestureLeft), (2, 20, .gestureDown), (2, -20, .gestureUp)] {
            var tracker = GestureTracker()
            let hits = (0..<20).compactMap { _ in tracker.move(dx: dx, dy: dy, distance: 100) }
            #expect(hits == [expected])
            #expect(tracker.isFinished)
        }
    }

    @Test func ignoresSmallMovementAndWaitsWhenDiagonal() {
        var tracker = GestureTracker()
        #expect(tracker.move(dx: 30, dy: -20, distance: 100) == nil)
        #expect(!tracker.isFinished, "手抖不应算手势，松开时仍按点按处理")
        var diagonal = GestureTracker()
        #expect(diagonal.move(dx: 100, dy: 95, distance: 100) == nil)
        #expect(diagonal.move(dx: 100, dy: 0, distance: 100) == .gestureRight)
    }

    @Test func splitsWheelTurnsIntoSteps() {
        var wheel = WheelStepper()
        #expect([4, 4, 4].map { wheel.turn($0) } == [0, 0, 1])
        #expect(wheel.turn(28) == 3)
        #expect(wheel.turn(-9) == 0, "换方向时重新累计")
        #expect(wheel.turn(-1) == -1)
    }

    /// 1.2 保存的文件仍能读取。
    @Test func readsSettingsFromVersion12() throws {
        let json = #"{"apps":[],"base":{"actions":[195,{"binding":{"_0":[128,2,1,82]}},83,{"binding":{"_0":[128,2,1,79]}}]}}"#
        let settings = try JSONDecoder().decode(MXSettings.self, from: Data(json.utf8))
        #expect(settings[app: nil][.gesture] == .binding(.keyboard(.control, 0x52)))
        #expect(settings[app: nil][.back] == .binding(.keyboard(.control, 0x4F)))
        #expect(!settings[app: nil].usesGestures && !settings[app: nil].usesThumbWheel)
    }

    @Test func reportsMovementAndWheelAsSigned() {
        #expect(MXMouse.signed([0xFF, 0xFE, 0, 5], 0) == -2)
        #expect(MXMouse.signed([0xFF, 0xFE, 0, 5], 2) == 5)
    }
}
