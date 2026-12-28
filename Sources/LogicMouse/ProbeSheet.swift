import LogicMouseCore
import SwiftUI

/// 检测其他罗技鼠标，生成可以公开提交的报告。
struct ProbeSheet: View {
    private static let newIssue = URL(string: "https://github.com/zhengsk/LogicMouse/issues/new")!

    @Environment(\.dismiss) private var dismiss
    @State private var report: DeviceProbe.Report?
    /// 每次加一就重新检测。
    @State private var attempt = 0
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("检测我的鼠标").font(.title3.bold())
                Text("只读取罗技设备的型号、功能和出厂配置，不会改动鼠标。报告不含序列号，也不含你设置的按键和宏，可以放心公开。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            if let report {
                Text(report.isUseful
                    ? "把报告提交到 GitHub，并写上鼠标型号。能否支持要看检测结果，还需要用实物测试。"
                    : "没有读到鼠标信息。请用 USB 线或蓝牙连接鼠标（不要用无线接收器），退出 G HUB 后重新检测。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("重新检测") { attempt += 1 }
                    .disabled(report == nil)
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(copied ? "已复制" : "复制报告", action: copy)
                    .disabled(report?.isUseful != true)
                Button("复制并前往 GitHub") {
                    copy()
                    NSWorkspace.shared.open(Self.newIssue)
                }
                .buttonStyle(.borderedProminent)
                .disabled(report?.isUseful != true)
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
        .task(id: attempt) {
            report = nil
            copied = false
            let result = await DeviceProbe.report()
            if !Task.isCancelled { report = result }
        }
    }

    @ViewBuilder private var content: some View {
        if let report {
            ScrollView {
                Text(report.text)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        } else {
            ProgressView("正在检测…")
        }
    }

    private func copy() {
        guard let report else { return }
        NSPasteboard.general.clearContents()
        // 用代码块包起来，粘贴到 GitHub 后不会乱。
        NSPasteboard.general.setString("```\n\(report.text)\n```\n", forType: .string)
        copied = true
    }
}
