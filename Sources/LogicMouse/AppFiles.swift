import Foundation
import LogicMouseCore

/// ~/Library/Application Support/LogicMouse 下的文件。
struct AppFiles {
    var folder = URL.applicationSupportDirectory.appending(path: "LogicMouse", directoryHint: .isDirectory)

    private var actionsFile: URL { folder.appending(path: "actions.json") }
    private var bookFile: URL { folder.appending(path: "profiles.json") }
    private var macrosFile: URL { folder.appending(path: "macros.json") }
    /// 鼠标里全部配置的副本。鼠标被其他软件重置，或换了一只时，可以写回去。
    private var copyFile: URL { folder.appending(path: "mouse-copy.json") }

    /// 每只鼠标第一次连接时的内容，按序列号分开保存。
    func originalBackup(serial: String) -> URL { folder.appending(path: "original-backup-\(serial).json") }

    /// 副本文件无法解析时当作没有。
    func loadCopy() -> (backup: MouseBackup, profiles: [StoredProfile])? {
        guard let backup = try? MouseBackup.load(from: copyFile), let profiles = try? backup.profiles() else { return nil }
        return (backup, profiles)
    }
    func saveCopy(_ backup: MouseBackup) throws {
        try createFolder()
        try backup.save(to: copyFile)
    }

    func loadActions() -> SoftwareActionTable { load(from: actionsFile) ?? .init() }
    func saveActions(_ table: SoftwareActionTable) throws { try save(table, to: actionsFile) }

    func loadBook() -> ProfileBook { load(from: bookFile) ?? .init() }
    func saveBook(_ book: ProfileBook) throws { try save(book, to: bookFile) }

    private var mxFile: URL { folder.appending(path: "mx-settings.json") }
    func loadMX() -> MXSettings { load(from: mxFile) ?? .init() }
    func saveMX(_ settings: MXSettings) throws { try save(settings, to: mxFile) }

    func loadMacros() -> MacroLibrary { load(from: macrosFile) ?? .init() }
    func saveMacros(_ library: MacroLibrary) throws { try save(library, to: macrosFile) }

    private func load<T: Decodable>(from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save(_ value: some Encodable, to url: URL) throws {
        try createFolder()
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    func saveOriginalBackup(_ backup: MouseBackup, serial: String) throws {
        let file = originalBackup(serial: serial)
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        try createFolder()
        try backup.save(to: file)
    }

    func hasOriginalBackup(serial: String) -> Bool {
        FileManager.default.fileExists(atPath: originalBackup(serial: serial).path)
    }

    /// 覆盖鼠标内容前留一份带时间的备份。
    func saveSafetyBackup(_ backup: MouseBackup) throws {
        let backups = folder.appending(path: "backups", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let stamp = backup.date.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))
        try backup.save(to: backups.appending(path: stamp + ".json"))
    }

    private func createFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
}
