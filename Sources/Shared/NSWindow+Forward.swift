import AppKit

extension NSWindow {
    /// Показывает окно поверх чужих. Обычной активации macOS может отказать приложению без значка в Dock,
    /// и тогда окно открывается позади остальных.
    func comeForward() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
