import AppKit

/// Значок в строке меню и его меню.
final class Tray: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let onAction: (Action) -> Void
    private let onSettings: () -> Void

    init(onAction: @escaping (Action) -> Void, onSettings: @escaping () -> Void) {
        self.onAction = onAction
        self.onSettings = onSettings
        super.init()
        item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Снимок")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    // Меню собирается при каждом открытии, чтобы сочетания были свежими.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for action in Action.allCases {
            let item = add(menu, action.title, #selector(menuAction))
            item.representedObject = action.rawValue
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            let title = NSMutableAttributedString(string: action.title)
            title.append(NSAttributedString(string: "   " + Settings.shared.hotKey(for: action).title,
                                            attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
            item.attributedTitle = title
        }
        menu.addItem(.separator())
        add(menu, "Открыть папку со снимками", #selector(openFolder))
        add(menu, "Настройки…", #selector(openSettings))
        menu.addItem(.separator())
        add(menu, "Выйти", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = Action(rawValue: raw) else { return }
        onAction(action)
    }

    @objc private func openFolder() {
        let folder = Settings.shared.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func openSettings() { onSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
