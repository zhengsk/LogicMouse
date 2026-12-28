import AppKit
import LogicMouseCore

@MainActor
enum ActionRunner {
    static func run(_ action: SoftwareAction, onError: @escaping @MainActor (String) -> Void) {
        switch action {
        case .openApp(let path):
            NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: .init()) { _, error in
                guard let message = error?.localizedDescription else { return }
                Task { @MainActor in onError("无法打开应用：\(message)") }
            }
        case .openURL(let text):
            guard let url = URL(string: text), url.scheme != nil, NSWorkspace.shared.open(url) else {
                return onError("无法打开网址：\(text)")
            }
        case .runShortcut(let name):
            launch("/usr/bin/shortcuts", ["run", name], label: "快捷指令“\(name)”", onError)
        case .shell(let command):
            launch("/bin/zsh", ["-lc", command], label: "命令", onError)
        }
    }

    private static func launch(_ tool: String, _ arguments: [String], label: String,
                               _ onError: @escaping @MainActor (String) -> Void) {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            if status != 0 { Task { @MainActor in onError("\(label)执行失败（退出码 \(status)）") } }
        }
        do { try process.run() } catch { onError("\(label)无法启动：\(error.localizedDescription)") }
    }
}
