import AppKit

/// Значок в Dock и главное меню, которое появляется вместе с ним.
@MainActor
enum Dock {
    static func apply(hidden: Bool = Settings.shared.hidesDockIcon) {
        let policy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        let front = NSApp.windows.first { $0.isKeyWindow && $0.styleMask.contains(.titled) }
        // Без значка меню не видно, а его ⌘Q посреди снимка закрывал бы приложение.
        NSApp.mainMenu = hidden ? NSMenu() : menu()
        NSApp.setActivationPolicy(policy)
        // При смене режима macOS уводит окна приложения назад.
        DispatchQueue.main.async { front?.comeForward() }
    }

    private static func menu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Настройки…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Скрыть «Снимок»", action: #selector(NSApplication.hide), keyEquivalent: "h")
        app.addItem(withTitle: "Выйти", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let window = NSMenu(title: "Окно")
        window.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let main = NSMenu()
        for submenu in [app, window] { main.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu }
        return main
    }
}
