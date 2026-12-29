#if DEBUG
import AppKit
import LogicMouseCore
import SwiftUI

/// `LogicMouse --snapshot <备份.json> <输出目录>`：不连接鼠标，把界面渲染成图片。
@MainActor
enum Snapshot {
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--snapshot"), arguments.count > i + 2 else { return false }
        do {
            let model = try AppModel.demo(.load(from: URL(filePath: arguments[i + 1])), damaged: true)
            let folder = URL(filePath: arguments[i + 2])
            let info = MouseInfo(name: "G502 X", dpiRange: 100...25600, dpiStep: 50, reportIntervals: [1, 2, 4, 8],
                                 sectorCount: 16, profileLimit: 5)
            try render(ProfileDetail(model: model, info: info), CGSize(width: 980, height: 700), to: folder.appending(path: "buttons.png"))
            try render(ProfileDetail(model: model, info: info), CGSize(width: 860, height: 590), to: folder.appending(path: "buttons-small.png"))
            try render(ProfileSidebar(model: model), CGSize(width: 220, height: 420), to: folder.appending(path: "sidebar.png"))
            model.selectedButton = 8
            for (name, dark) in [("macro-button", false), ("macro-button-dark", true)] {
                try render(ProfileDetail(model: model, info: info), CGSize(width: 980, height: 700), dark: dark, to: folder.appending(path: name + ".png"))
            }
            let macro = MacroTemplate.all[1].macro(page: 6)
            for (name, dark) in [("editor", false), ("editor-dark", true)] {
                try render(MacroEditor(draft: .init(macro: macro, isNew: false), useCount: 1, bindTarget: "G4", save: { _, _ in }, delete: { _ in }),
                           CGSize(width: 580, height: 640), dark: dark, to: folder.appending(path: name + ".png"))
            }
            try render(MacroEditor(draft: .init(macro: Macro(name: "", page: 7), isNew: true), useCount: 0, bindTarget: "G4", save: { _, _ in }, delete: { _ in }),
                       CGSize(width: 580, height: 640), to: folder.appending(path: "editor-empty.png"))
            model.selectedProfile = 5
            try render(VStack(spacing: 0) {
                MismatchBanner(savedAt: .now, isBusy: false, apply: {}, keep: {})
                ProfileDetail(model: model, info: info)
            }, CGSize(width: 980, height: 740), to: folder.appending(path: "damaged.png"))
            model.setLayer(.gShift)
            model.selectedProfile = 3
            try render(ProfileDetail(model: model, info: info), CGSize(width: 980, height: 700), to: folder.appending(path: "gshift.png"))
            let profile = model.profiles[1].draft
            try render(SensorPage(profile: profile, info: info, activeStage: 2, selectStage: { _ in }, edit: { _ in }),
                       CGSize(width: 800, height: 640), to: folder.appending(path: "sensor.png"))
            let mx = MXModel.demo()
            if let info = mx.info {
                for (name, dark) in [("mx", false), ("mx-dark", true)] {
                    try render(MXDetail(model: mx, info: info), CGSize(width: 980, height: 700), dark: dark, to: folder.appending(path: name + ".png"))
                }
                try render(MXDetail(model: mx, info: info), CGSize(width: 860, height: 590), to: folder.appending(path: "mx-small.png"))
                if MXModel.showsGestures {
                    mx.selectedButton = .gestureLeft
                    try render(MXDetail(model: mx, info: info), CGSize(width: 980, height: 700), to: folder.appending(path: "mx-gesture.png"))
                    for button in MXButton.gestures { mx.set(nil, for: button) }
                    mx.selectedButton = .gesture
                    try render(MXDetail(model: mx, info: info), CGSize(width: 860, height: 590), to: folder.appending(path: "mx-no-gesture.png"))
                }
                try render(MXSidebar(model: mx), CGSize(width: 220, height: 300), to: folder.appending(path: "mx-sidebar.png"))
            }
        } catch {
            print("快照失败：\(error)")
        }
        return true
    }

    private static func render(_ view: some View, _ size: CGSize, dark: Bool = false, to url: URL) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.6)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
