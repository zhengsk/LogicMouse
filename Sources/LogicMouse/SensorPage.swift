import LogicMouseCore
import SwiftUI

struct SensorPage: View {
    let profile: OnboardProfile
    let info: MouseInfo
    /// 鼠标正在使用的档位；显示的不是当前配置时为 nil。
    let activeStage: Int?
    let selectStage: (Int) -> Void
    let edit: ((inout OnboardProfile) -> Void) -> Void

    var body: some View {
        Form {
            Section {
                ForEach(0..<OnboardProfile.dpiStageCount, id: \.self) { stage in
                    DPIStageRow(stage: stage, value: profile[dpiStage: stage], range: info.dpiRange, step: info.dpiStep,
                                isDefault: profile.defaultDPIIndex == stage, isShift: profile.shiftDPIIndex == stage, isActive: activeStage == stage,
                                activate: activeStage == nil ? nil : { selectStage(stage) },
                                onChange: { value in edit { $0[dpiStage: stage] = value } })
                }
            } header: {
                Text("DPI 档位")
            } footer: {
                Text("“提高/降低/循环 DPI”会在这五档之间切换。点左侧圆点可以立即换档。")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Picker("默认档位", selection: Binding(
                    get: { profile.defaultDPIIndex }, set: { v in edit { $0.defaultDPIIndex = v } })) {
                    StageOptions(profile: profile)
                }
                Picker("瞄准档位（按住“瞄准 DPI”时）", selection: Binding(
                    get: { profile.shiftDPIIndex }, set: { v in edit { $0.shiftDPIIndex = v } })) {
                    StageOptions(profile: profile)
                }
            }
            Section("回报率") {
                Picker("每秒上报次数", selection: Binding(
                    get: { profile.reportInterval }, set: { v in edit { $0.reportInterval = v } })) {
                    ForEach(info.reportIntervals, id: \.self) { ms in Text(verbatim: "\(1000 / ms) Hz").tag(ms) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct StageOptions: View {
    let profile: OnboardProfile

    var body: some View {
        ForEach(0..<OnboardProfile.dpiStageCount, id: \.self) { stage in
            Text(verbatim: String(localized: "第 \(stage + 1) 档（\(String(profile[dpiStage: stage]))）")).tag(stage)
        }
    }
}

private struct DPIStageRow: View {
    let stage: Int
    let value: Int
    let range: ClosedRange<Int>
    let step: Int
    let isDefault: Bool
    let isShift: Bool
    let isActive: Bool
    let activate: (() -> Void)?
    let onChange: (Int) -> Void

    /// 滑块只覆盖常用区间，更高的数值可以直接输入。
    private static let sliderLimit = 6400

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: Binding(get: { Double(min(value, Self.sliderLimit)) }, set: { commit(Int($0)) }),
                       in: Double(range.lowerBound)...Double(Self.sliderLimit))
                    .accessibilityLabel("第 \(stage + 1) 档 DPI")
                TextField("DPI", value: Binding(get: { value }, set: commit), format: .number.grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 70)
            }
        } label: {
            HStack(spacing: 10) {
                Button { activate?() } label: {
                    Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                }
                .buttonStyle(.plain)
                .disabled(activate == nil)
                .accessibilityLabel("使用第 \(stage + 1) 档")
                Text("第 \(stage + 1) 档").fontWeight(isActive ? .semibold : .regular)
                Text(tags).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var tags: String {
        [isActive ? String(localized: "使用中") : nil, isDefault ? String(localized: "默认") : nil, isShift ? String(localized: "瞄准") : nil].compactMap(\.self).joined(separator: " · ")
    }

    private func commit(_ raw: Int) {
        let snapped = (raw + step / 2) / step * step
        let clamped = min(max(snapped, range.lowerBound), range.upperBound)
        if clamped != value { onChange(clamped) }
    }
}
