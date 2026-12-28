import AppKit

/// 界面语言。默认跟随系统，也可以单独指定。
enum AppLanguage: String, CaseIterable {
    case system = "", chinese = "zh-Hans", english = "en"

    private static let key = "AppleLanguages"

    static var current: AppLanguage {
        // 只看本软件自己的设置，不看系统的语言列表。
        let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        guard let code = (own?[key] as? [String])?.first else { return .system }
        return code.hasPrefix("zh") ? .chinese : .english
    }

    /// 语言在启动时确定，所以更改后需要重新打开。
    @MainActor
    static func change(to language: AppLanguage) {
        guard language != current else { return }
        if language == .system {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: key)
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "重新打开 LogicMouse 后，新的语言才会生效")
        alert.addButton(withTitle: String(localized: "现在重新打开"))
        alert.addButton(withTitle: String(localized: "稍后"))
        if alert.runModal() == .alertFirstButtonReturn { relaunch() }
    }

    @MainActor
    private static func relaunch() {
        // 等本进程退出后再打开，避免两个实例同时与鼠标通信。
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; open \"$1\"",
                             String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }
}
