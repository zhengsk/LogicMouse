import AppKit
import SwiftUI

/// 屏幕下方短暂出现的提示，不抢焦点，也不挡鼠标点击。
@MainActor
final class OverlayPanel {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    func show(title: String, detail: String) {
        let panel = panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: OverlayContent(title: title, detail: detail))
        panel.contentView = host
        let size = host.fittingSize
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.minY + 90, width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }
}

private struct OverlayContent: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.title2.bold().monospacedDigit())
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.separator) }
        .padding(6)
    }
}
