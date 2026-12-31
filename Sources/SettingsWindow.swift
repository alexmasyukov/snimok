import AppKit
import SwiftUI

/// Окно настроек: первый раз по центру экрана, потом там, где его оставили.
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let frameName = "settings"
    private(set) lazy var window = make()

    func show() {
        window.comeForward()
        Toast.isPreviewing = true
    }

    func windowWillClose(_ notification: Notification) { Toast.isPreviewing = false }

    private func make() -> NSWindow {
        let area = (NSScreen.underMouse ?? NSScreen.screens[0]).visibleFrame
        let host = NSHostingController(rootView: SettingsView())
        // Иначе окно получает размер только при показе и вырастает вправо и вниз от того места, где стояло.
        host.sizingOptions = []
        let w = NSWindow(contentViewController: host)
        w.title = "Настройки"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let size = CGSize(width: SettingsView.size.width, height: min(SettingsView.size.height, area.height - 60))
        w.setContentSize(size)
        if w.setFrameUsingName(Self.frameName) {
            // Размер в прошлой версии мог быть другим, запоминается только место.
            let corner = CGPoint(x: w.frame.minX, y: w.frame.maxY)
            w.setContentSize(size)
            w.setFrameTopLeftPoint(corner)
        } else {
            w.setFrameOrigin(CGPoint(x: (area.midX - w.frame.width / 2).rounded(), y: (area.midY - w.frame.height / 2).rounded()))
        }
        w.setFrameAutosaveName(Self.frameName)
        w.delegate = self
        return w
    }
}

extension NSWindow {
    /// Показывает окно поверх чужих. Обычной активации macOS может отказать приложению без значка в Dock,
    /// и тогда окно открывается позади остальных.
    func comeForward() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
