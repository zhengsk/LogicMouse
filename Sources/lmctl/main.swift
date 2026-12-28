import AppKit
import Foundation
import LogicMouseCore

func describe(_ stored: StoredProfile, active: Int) {
    let p = stored.profile
    print("\n配置 \(stored.number)\(stored.number == active ? "（使用中）" : "")\(stored.enabled ? "" : "（未启用）")\(stored.isDamaged ? "（内容已损坏，以下为出厂内容）" : "")")
    print("  回报率 \(1000 / max(p.reportInterval, 1)) Hz，DPI",
          (0..<OnboardProfile.dpiStageCount).map { "\(p[dpiStage: $0])" }.joined(separator: " / "),
          "默认第 \(p.defaultDPIIndex + 1) 档，瞄准第 \(p.shiftDPIIndex + 1) 档")
    for button in PhysicalButton.g502X {
        let cells = Layer.allCases.map { layer -> String in
            let b = p[layer, button.index]
            let keys = ActionCatalog.shortcutText(for: b).map { " [\($0)]" } ?? ""
            if case .macro(let page, let offset) = b { return "宏（扇区 \(page)，偏移 \(offset)）" }
            return ActionCatalog.title(for: b) + keys
        }
        print("  \(button.tag) \(button.name)：\(cells[0]) ｜ G-Shift：\(cells[1])")
    }
}

func selfTest(_ mouse: MouseDevice) async throws {
    let active = try await mouse.activeProfile()
    let profiles = try await mouse.readProfiles()
    guard let target = profiles.last(where: { !$0.enabled && $0.number != active }) else {
        print("没有未启用的配置可供测试，已跳过。")
        return
    }
    print("在未启用的配置 \(target.number) 上测试写入…")
    var modified = target.profile
    modified[.normal, 9] = .keyboard(.command, 0x06)
    modified[.gShift, 9] = .consumer(0x00CD)
    modified[dpiStage: 0] = 850

    var failure: (any Error)?
    do {
        try await mouse.write(modified, number: target.number)
        let check = try await mouse.readProfiles()[target.number - 1].profile
        guard check.sector == modified.sector else { throw MouseError.verifyFailed }
        print("  写入并回读：一致")
    } catch { failure = error }

    try await mouse.write(target.profile, number: target.number)
    let after = try await mouse.readProfiles()
    print("  还原：", after == profiles ? "与测试前完全相同" : "不一致！")
    let activeAfter = try await mouse.activeProfile()
    print("  使用中的配置：\(active) → \(activeAfter)")
    if let failure { throw failure }
    guard after == profiles, activeAfter == active else { throw MouseError.verifyFailed }
}

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.first == "probe" {
    guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.chengguan.LogicMouse").isEmpty else {
        FileHandle.standardError.write(Data("请先退出 LogicMouse，再运行检测。/ Quit LogicMouse first.\n".utf8))
        exit(1)
    }
    print(await withCheckedContinuation { done in
        DispatchQueue.global().async { done.resume(returning: DeviceProbe.report()) }
    })
    exit(0)
}

let mouse = MouseDevice()
do {
    let events = try await mouse.start()
    let connected = await withTaskGroup(of: Bool.self) { group in
        group.addTask {
            for await event in events { if case .connected = event { return true } }
            return false
        }
        group.addTask { try? await Task.sleep(for: .seconds(2)); return false }
        defer { group.cancelAll() }
        return await group.next() ?? false
    }
    guard connected else { throw MouseError.notConnected }
    let info = try await mouse.identify()

    switch (arguments.first, arguments.dropFirst().first) {
    case (nil, _), ("info", _):
        let active = try await mouse.activeProfile()
        print("\(info.name)  DPI \(info.dpiRange) 步进 \(info.dpiStep)  回报间隔 \(info.reportIntervals) ms")
        print("板载模式：", try await mouse.isOnboardMode() ? "是" : "否")
        let dpi = try await mouse.currentDPI()
        print("当前 DPI：\(dpi.dpi)（第 \(dpi.stage + 1) 档）")
        for profile in try await mouse.readProfiles() { describe(profile, active: active) }
    case ("sectors", _):
        for sector in 0..<info.sectorCount {
            let data = try await mouse.readSector(UInt16(sector))
            let isBlank = data.allSatisfy { $0 == 0xFF } || data.allSatisfy { $0 == 0 }
            print(sector, isBlank ? "空" : CRC16.isValid(data) ? "有效" : "有内容，校验和不符",
                  data.prefix(24).map { String(format: "%02x", $0) }.joined(separator: " "))
        }
    case ("dump", let number?):
        guard let sector = UInt16(number) else { exit(64) }
        print(try await mouse.readSector(sector).map { String(format: "%02x", $0) }.joined())
    case ("backup", let path?):
        try await mouse.makeBackup().save(to: URL(filePath: path))
        print("已备份到", path)
    case ("restore", let path?):
        try await mouse.restore(MouseBackup.load(from: URL(filePath: path)))
        try await mouse.activate(profile: mouse.activeProfile())
        print("已从备份还原")
    case ("selftest", _):
        try await selfTest(mouse)
        print("自检通过")
    default:
        print("用法：lmctl [info | probe | sectors | dump <扇区> | backup <文件> | restore <文件> | selftest]")
        exit(64)
    }
} catch {
    FileHandle.standardError.write(Data("错误：\(error.localizedDescription)\n".utf8))
    exit(1)
}
