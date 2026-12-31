import AppKit

/// Значок в строке меню и его меню.
@MainActor
final class Tray: NSObject, NSMenuDelegate {
    var isRecording = false { didSet { showIcon() } }
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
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
        menu.items = items()
    }

    private func items() -> [NSMenuItem] {
        let stop = isRecording ? [ActionItem("Остановить запись") { [onAction] in onAction(.video) }, .separator()] : []
        let actions = Action.allCases.filter { !(isRecording && $0.isVideo) }.map(item)
        return stop + actions + [
            .separator(),
            ActionItem("Открыть папку со снимками") { Self.open(Settings.shared.folder) },
            ActionItem("Открыть папку с видео") { Self.open(Settings.shared.videoFolder) },
            ActionItem("Настройки…", onClick: onSettings),
            .separator(),
            ActionItem("Выйти") { NSApp.terminate(nil) },
        ]
    }

    private func item(for action: Action) -> NSMenuItem {
        let item = ActionItem(action.title, symbol: action.symbol) { [onAction] in onAction(action) }
        let title = NSMutableAttributedString(string: action.title)
        title.append(NSAttributedString(string: "   " + Settings.shared.hotKey(for: action).title,
                                        attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
        item.attributedTitle = title
        return item
    }

    private static func open(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
