import CoreTransferable
import LogicMouseCore
import SwiftUI

/// 从动作库拖到按键上的内容。
struct BindingPayload: Codable, Transferable {
    let bytes: [UInt8]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

struct ButtonsPage: View {
    let model: AppModel
    let profile: OnboardProfile

    var body: some View {
        HStack(spacing: 0) {
            ActionLibrary(model: model, button: selectedButton, layer: model.layer,
                          binding: profile[model.layer, model.selectedButton])
                .frame(width: 300)
            Divider()
            VStack(spacing: 0) {
                LayerPicker(layer: model.layer, hasGShiftKey: hasGShiftKey, select: model.setLayer)
                    .padding(.top, 14)
                MouseMap(art: .g502X, callouts: callouts, selected: model.selectedButton,
                         select: { model.selectedButton = $0 },
                         drop: { model.bind(ButtonBinding(bytes: $0.bytes), to: $1) })
                    .padding(16)
                Text("点选按键后在左侧选择动作，也可以把动作拖过来。按一下鼠标上的按键即可选中它（左右键除外）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedButton: PhysicalButton {
        PhysicalButton.g502X.first { $0.index == model.selectedButton } ?? PhysicalButton.g502X[0]
    }

    private var callouts: [Callout] {
        PhysicalButton.buttons(for: model.layer).map { button in
            let binding = profile[model.layer, button.index]
            return Callout(id: button.index, tag: button.tag, name: button.name, action: model.title(for: binding),
                           symbol: model.symbol(for: binding),
                           isSet: binding != .unset, isCustom: binding != button.factoryBinding(in: model.layer))
        }
    }

    private var hasGShiftKey: Bool {
        PhysicalButton.normalLayer.contains { profile[.normal, $0.index] == .function(.gShift) }
    }
}

private struct LayerPicker: View {
    let layer: Layer
    let hasGShiftKey: Bool
    let select: (Layer) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Picker("层", selection: Binding(get: { layer }, set: { select($0) })) {
                Text("普通").tag(Layer.normal)
                Text("按住 G-Shift").tag(Layer.gShift)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            Label("还没有按键设为 G-Shift，这一层暂时无法触发", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.orange)
                .opacity(layer == .gShift && !hasGShiftKey ? 1 : 0)
        }
    }
}
