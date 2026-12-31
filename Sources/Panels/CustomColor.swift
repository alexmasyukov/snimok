import AppKit

/// Свой цвет: системная палитра поверх редактора.
@MainActor
final class CustomColor: NSObject {
    private let onChange: (NSColor) -> Void

    init(onChange: @escaping (NSColor) -> Void) { self.onChange = onChange }

    func choose(from color: NSColor, over window: NSWindow?) {
        let panel = NSColorPanel.shared
        panel.hidesOnDeactivate = false
        panel.showsAlpha = false
        panel.level = NSWindow.Level(rawValue: (window?.level.rawValue ?? 0) + 1)
        panel.color = color
        panel.setTarget(self)
        panel.setAction(#selector(change))
        panel.orderFront(nil)
    }

    @objc private func change(_ panel: NSColorPanel) { onChange(panel.color) }

    /// Палитра одна на всё приложение и сама вместе с редактором не закрывается.
    static func close() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.orderOut(nil)
    }
}
