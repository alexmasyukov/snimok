import AppKit

/// Разрешение macOS на запись экрана.
@MainActor
enum ScreenAccess {
    static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    static func request() { if !isGranted { CGRequestScreenCaptureAccess() } }

    /// Без разрешения объясняет, где его включить.
    static func check() -> Bool {
        if isGranted { return true }
        CGRequestScreenCaptureAccess()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Нужен доступ к записи экрана"
        alert.informativeText = "Включи «Снимок» в Системных настройках: Конфиденциальность и безопасность → Запись экрана. Потом перезапусти приложение."
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Позже")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
}
