import LogicMouseCore
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    private enum Device { case g502X, mx }

    let model: AppModel
    let mx: MXModel
    @State private var showsProbe = false
    @State private var choice: Device?

    /// 两只都可用时由用户选择，否则显示可用的那只。
    private var device: Device {
        guard mx.info != nil else { return .g502X }
        guard hasG502X else { return .mx }
        return choice ?? .g502X
    }

    private var hasG502X: Bool {
        switch model.state {
        case .searching, .needsPermission: false
        case .loading, .ready, .failed: true
        }
    }

    var body: some View {
        content
            .toolbar {
                if hasG502X, let info = mx.info {
                    ToolbarItem(placement: .navigation) {
                        Picker("鼠标", selection: Binding(get: { device }, set: { choice = $0 })) {
                            Text(verbatim: "G502 X").tag(Device.g502X)
                            Text(info.name).tag(Device.mx)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if device == .mx, let info = mx.info { MXEditor(model: mx, info: info) } else { switch model.state {
            case .ready(let info): EditorView(model: model, info: info)
            case .needsPermission: PermissionView()
            case .searching: SearchingView { showsProbe = true }
            case .loading: ProgressView("正在读取鼠标里的配置…")
            case .failed(let message): FailureView(message: message) { Task { await model.reload() } }
            } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showsProbe) { ProbeSheet() }
        .onAppear { model.setWindowVisible(true) }
        .onDisappear {
            model.setWindowVisible(false)
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

private struct SearchingView: View {
    let probe: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("没有找到支持的鼠标", systemImage: "cable.connector")
        } description: {
            Text("请用 USB 线连接有线版 G502 X，或用蓝牙连接 MX Master 3，连接后会自动识别。\n用的是其他罗技鼠标？可以检测一下，看看能否支持。")
        } actions: {
            Button("检测我的鼠标…", action: probe)
        }
    }
}

private struct PermissionView: View {
    var body: some View {
        ContentUnavailableView {
            Label("需要“输入监控”权限", systemImage: "lock.shield")
        } description: {
            Text("macOS 要求有此权限才能与鼠标通信。\n请在“系统设置 → 隐私与安全性 → 输入监控”中打开 LogicMouse，然后重新打开本软件。\n本软件不读取键盘输入。")
        } actions: {
            Button("打开系统设置") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct FailureView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("无法读取鼠标", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("重试", action: retry)
        }
    }
}

private struct EditorView: View {
    let model: AppModel
    let info: MouseInfo

    var body: some View {
        NavigationSplitView {
            ProfileSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                if let date = model.mismatchedCopy {
                    MismatchBanner(savedAt: date, isBusy: model.isBusy,
                                   apply: { Task { await model.applyCopy() } }, keep: { Task { await model.keepMouseContents() } })
                }
                ProfileDetail(model: model, info: info)
            }
        }
        .navigationTitle(info.name)
        .toolbar { EditorToolbar(model: model) }
        .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(notice: model.notice) }
    }
}

/// 换了一只鼠标，或鼠标被其他软件改过。
struct MismatchBanner: View {
    let savedAt: Date
    let isBusy: Bool
    let apply: () -> Void
    let keep: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.title3).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("鼠标里的设置和这台 Mac 上保存的不一样").fontWeight(.semibold)
                Text("可能换了一只鼠标，或被其他软件改过。上次保存：\(savedAt, format: .dateTime.month().day().hour().minute())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("保留鼠标现有设置", action: keep)
            Button("写入我保存的设置", action: apply).buttonStyle(.borderedProminent)
        }
        .disabled(isBusy)
        .padding(12)
        .background(.orange.opacity(0.12))
    }
}

private struct EditorToolbar: ToolbarContent {
    let model: AppModel

    /// 正在使用的配置里的五档 DPI。
    private var stages: [Int] {
        guard let active = model.profiles.first(where: { $0.number == model.activeProfile }) else { return [] }
        return (0..<OnboardProfile.dpiStageCount).map { active.saved[dpiStage: $0] }
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            DPIMenu(dpi: model.dpi, stages: stages) { stage in Task { await model.selectDPIStage(stage) } }
        }
        ToolbarItem(placement: .primaryAction) {
            SaveStatus(isBusy: model.isBusy, hasChanges: model.hasUnsavedChanges) { Task { await model.save() } }
        }
        ToolbarItem(placement: .primaryAction) { BackupMenu(model: model) }
    }
}

/// 显示鼠标当前的 DPI，点开可以直接换档。
private struct DPIMenu: View {
    let dpi: DPIStatus?
    let stages: [Int]
    let select: (Int) -> Void

    var body: some View {
        Menu {
            Picker("DPI 档位", selection: Binding(get: { dpi?.stage ?? -1 }, set: { select($0) })) {
                ForEach(stages.indices, id: \.self) { stage in
                    Text(verbatim: String(localized: "第 \(stage + 1) 档 · \(String(stages[stage])) DPI")).tag(stage)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label { Text(verbatim: dpi.map { "\($0.value) DPI" } ?? "— DPI") } icon: { Image(systemName: "scope") }
                .labelStyle(.titleAndIcon)
                .monospacedDigit()
        }
        .disabled(dpi == nil)
        .help(dpi.map { "鼠标当前使用第 \($0.stage + 1) 档，点按可换档" } ?? "正在读取当前 DPI")
    }
}

/// 更改会自动写入；按钮用于立即写入，或在失败后重试。
private struct SaveStatus: View {
    let isBusy: Bool
    let hasChanges: Bool
    let save: () -> Void

    var body: some View {
        if hasChanges, !isBusy {
            Button("立即写入", action: save).keyboardShortcut("s")
        } else {
            Label(isBusy ? "正在写入…" : "已写入鼠标", systemImage: isBusy ? "arrow.triangle.2.circlepath" : "checkmark.circle")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
        }
    }
}

private struct BackupMenu: View {
    let model: AppModel
    @State private var confirmsRestore = false

    var body: some View {
        Menu("备份", systemImage: "externaldrive") {
            Button("备份鼠标配置…", action: export)
            Button("从备份还原…", action: importBackup)
            Divider()
            Button("还原到这只鼠标首次连接时…") { confirmsRestore = true }
        }
        .disabled(model.isBusy)
        .confirmationDialog("还原到这只鼠标首次连接本软件时的配置？", isPresented: $confirmsRestore) {
            Button("还原", role: .destructive) {
                if let url = model.originalBackupURL { Task { await model.restoreBackup(from: url) } }
            }
        } message: {
            Text("鼠标里现有的全部配置会被覆盖。")
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = String(localized: "G502X-备份.json")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.exportBackup(to: url) }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = String(localized: "鼠标里现有的全部配置和宏会被备份内容覆盖。")
        panel.prompt = String(localized: "还原")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.restoreBackup(from: url) }
    }
}

private struct NoticeBar: View {
    let notice: Notice?

    var body: some View {
        VStack {
            if let notice {
                Label(notice.text, systemImage: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(notice.isError ? .red : .green)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: notice)
    }
}

