import LogicMouseCore
import SwiftUI

/// 正在编辑的宏。
struct MacroDraft: Identifiable {
    let macro: Macro
    let isNew: Bool
    var id: Macro.ID { macro.id }
}

struct MacroEditor: View {
    let isNew: Bool
    /// 正在使用这个宏的按键数量，删除前用来提醒。
    let useCount: Int
    /// 保存后要设置的按键；已经设好时为 nil。
    let bindTarget: String?
    let save: (Macro, Bool) -> Void
    let delete: (Macro) -> Void

    @State private var macro: Macro
    @State private var recorder = KeyRecorder()
    @State private var recordsPauses = false
    @State private var lastStroke: TimeInterval?
    @Environment(\.dismiss) private var dismiss

    init(draft: MacroDraft, useCount: Int, bindTarget: String?, save: @escaping (Macro, Bool) -> Void, delete: @escaping (Macro) -> Void) {
        isNew = draft.isNew
        self.useCount = useCount
        self.bindTarget = bindTarget
        self.save = save
        self.delete = delete
        _macro = State(initialValue: draft.macro)
    }

    var body: some View {
        VStack(spacing: 0) {
            MacroHeader(name: $macro.name, mode: $macro.mode)
                .padding(20)
            Divider()
            StepList(steps: $macro.steps, isRecording: recorder.isRecording)
            Divider()
            HStack {
                Button(recorder.isRecording ? "停止录制" : "录制按键", systemImage: recorder.isRecording ? "stop.fill" : "record.circle", action: toggleRecording)
                    .tint(.red)
                    .buttonStyle(.borderedProminent)
                Toggle("录下停顿", isOn: $recordsPauses)
                    .help("把每次按键之间的真实间隔也录进去")
                Spacer()
                AddStepMenu { macro.steps += $0 }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            if recorder.isRecording { RecordingAccessHint().padding(.bottom, 10) }
            Divider()
            MacroFooter(gap: $macro.gap, duration: macro.duration, used: macro.program.count, isEmpty: macro.steps.isEmpty, problem: macro.problem)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            Divider()
            EditorButtons(isNew: isNew, useCount: useCount, bindTarget: bindTarget, canSave: macro.problem == nil,
                          cancel: { dismiss() },
                          delete: { delete(macro); dismiss() },
                          save: { save(macro, $0); dismiss() })
                .padding(20)
        }
        .frame(width: 580, height: 640)
        .onDisappear { recorder.stop() }
    }

    private func toggleRecording() {
        guard !recorder.isRecording else { return recorder.stop() }
        lastStroke = nil
        recorder.start { stroke in
            if recordsPauses, let lastStroke {
                // 精确到 10 毫秒就够了，数字也更好读。
                let pause = Int(((stroke.time - lastStroke) * 100).rounded()) * 10
                if pause >= 20 { macro.steps.append(MacroStep(.delay(min(pause, IntegerField.maximumDelay)))) }
            }
            lastStroke = stroke.time
            macro.steps.append(MacroStep(.key(stroke.modifiers, stroke.usage)))
        }
    }
}

private struct MacroHeader: View {
    @Binding var name: String
    @Binding var mode: Macro.Mode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("宏的名称", text: $name)
                .textFieldStyle(.plain)
                .font(.title2.bold())
            Picker("触发方式", selection: $mode) {
                Text("按一下执行一遍").tag(Macro.Mode.once)
                Text("按住时重复，松开停止").tag(Macro.Mode.whileHeld)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

private struct StepList: View {
    @Binding var steps: [MacroStep]
    let isRecording: Bool

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach($steps) { $step in
                    StepRow(step: $step) { steps.removeAll { $0.id == step.id } }
                }
                .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            }
            .onChange(of: steps.last?.id) { _, last in
                if let last { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .overlay {
            if steps.isEmpty {
                ContentUnavailableView(isRecording ? "正在录制，请按键…" : "还没有步骤",
                                       systemImage: isRecording ? "record.circle" : "list.bullet.rectangle",
                                       description: Text("录制一串按键，或从“添加步骤”里选择。"))
            }
        }
    }
}

private struct StepRow: View {
    @Binding var step: MacroStep
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: step.symbol)
                .foregroundStyle(step.isDelay ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .frame(width: 22)
            if case .delay(let ms) = step.kind {
                Text("等待")
                IntegerField(label: "等待时间", value: ms, range: 1...IntegerField.maximumDelay) { step.kind = .delay($0) }
                Text("毫秒").foregroundStyle(.secondary)
            } else {
                Text(step.title)
                KeyCap(text: step.shortcut == step.title ? nil : step.shortcut)
            }
            Spacer()
            Button("删除这一步", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}

private struct AddStepMenu: View {
    let add: ([MacroStep]) -> Void
    @State private var asksForText = false

    var body: some View {
        Menu("添加步骤", systemImage: "plus") {
            Button("等待", systemImage: "clock") { add([MacroStep(.delay(200))]) }
            Button("输入文字…", systemImage: "character.cursor.ibeam") { asksForText = true }
            Divider()
            ForEach(ActionCatalog.categories) { category in
                Menu(category.title) {
                    ForEach(category.actions.filter { MacroStep(binding: $0.binding) != nil }) { action in
                        Button(action.title, systemImage: action.symbol) {
                            if let step = MacroStep(binding: action.binding) { add([step]) }
                        }
                    }
                }
            }
        }
        .fixedSize()
        .sheet(isPresented: $asksForText) {
            TextPrompt(title: "输入文字", placeholder: "例如：hello@example.com",
                       note: String(localized: "支持英文、数字和符号。鼠标是模拟按键，执行时请切换到英文输入法。"),
                       validate: { MacroText.steps(for: $0) == nil ? String(localized: "含有键盘无法直接输入的字符（例如中文）。") : nil }) {
                add(MacroText.steps(for: $0) ?? [])
            }
        }
    }
}

private struct MacroFooter: View {
    @Binding var gap: Int
    let duration: Int
    let used: Int
    let isEmpty: Bool
    let problem: String?

    var body: some View {
        HStack(spacing: 8) {
            Text("步骤间隔")
            IntegerField(label: "步骤间隔", value: gap, range: 0...5000) { gap = $0 }
            Text("毫秒").foregroundStyle(.secondary)
            Spacer()
            if let problem, !isEmpty {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else {
                Text("执行一遍约 \(Double(duration) / 1000, format: .number.precision(.fractionLength(0...2))) 秒").foregroundStyle(.secondary)
            }
            Gauge(value: min(Double(used), Double(Macro.capacity)), in: 0...Double(Macro.capacity)) { Text("空间") }
                .gaugeStyle(.accessoryLinearCapacity)
                .labelsHidden()
                .tint(used > Macro.capacity ? .red : .accentColor)
                .frame(width: 80)
                .help("已用 \(used) / \(Macro.capacity) 字节，每个宏的空间是固定的")
        }
        .font(.callout)
    }
}

private struct EditorButtons: View {
    let isNew: Bool
    let useCount: Int
    let bindTarget: String?
    let canSave: Bool
    let cancel: () -> Void
    let delete: () -> Void
    let save: (Bool) -> Void
    @State private var confirmsDelete = false

    var body: some View {
        HStack {
            if !isNew {
                Button("删除宏…", role: .destructive) { confirmsDelete = true }
                    .confirmationDialog("删除这个宏？", isPresented: $confirmsDelete) {
                        Button("删除", role: .destructive, action: delete)
                    } message: {
                        Text(useCount == 0 ? "没有按键在使用它。" : "有 \(useCount) 处按键在使用它，删除后会恢复默认动作。")
                    }
            }
            Spacer()
            Button("取消", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            if let bindTarget {
                Button("仅保存") { save(false) }.disabled(!canSave)
                Button("保存并设到 \(bindTarget)") { save(true) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            } else {
                Button("保存") { save(false) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
        }
    }
}

/// 每次键入都立即生效的整数输入框，不需要按回车确认。
struct IntegerField: View {
    static let maximumDelay = 60_000

    let label: LocalizedStringKey
    let value: Int
    let range: ClosedRange<Int>
    let onChange: (Int) -> Void

    var body: some View {
        TextField(label, text: Binding(get: { String(value) }, set: { text in
            let number = Int(text.filter(\.isASCII).filter(\.isNumber).prefix(6)) ?? range.lowerBound
            onChange(min(max(number, range.lowerBound), range.upperBound))
        }))
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .frame(width: 64)
    }
}

/// 键帽样式的快捷键文字。
struct KeyCap: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 4))
        }
    }
}
