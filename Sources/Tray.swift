import AppKit

/// Значок в строке меню и его меню.
final class Tray: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var isRecording = false { didSet { showIcon() } }
    private let onAction: (Action) -> Void
    private let onSettings: () -> Void

    init(onAction: @escaping (Action) -> Void, onSettings: @escaping () -> Void) {
        self.onAction = onAction
        self.onSettings = onSettings
        super.init()
        showIcon()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    private func showIcon() {
        item.button?.image = NSImage(systemSymbolName: isRecording ? "record.circle.fill" : "camera.viewfinder",
                                     accessibilityDescription: isRecording ? "Идёт запись" : "Снимок")
        item.button?.contentTintColor = isRecording ? .systemRed : nil
    }

    // Меню собирается при каждом открытии, чтобы сочетания были свежими.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if isRecording {
            add(menu, "Остановить запись", #selector(menuAction)).representedObject = Action.video.rawValue
            menu.addItem(.separator())
        }
        for action in Action.allCases where !(isRecording && action.isVideo) {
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
        add(menu, "Открыть папку с видео", #selector(openVideoFolder))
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

    @objc private func openFolder() { open(Settings.shared.folder) }
    @objc private func openVideoFolder() { open(Settings.shared.videoFolder) }

    private func open(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func openSettings() { onSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
