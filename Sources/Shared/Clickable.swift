import AppKit

/// Кнопка, которой достаточно замыкания.
final class ActionButton: NSButton {
    private let onClick: () -> Void

    init(_ title: String, key: String = "", icon: NSImage? = nil, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .push
        keyEquivalent = key
        if let icon {
            image = icon
            imagePosition = .imageLeading
        }
        target = self
        action = #selector(click)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func click() { onClick() }
}

/// Пункт меню, которому достаточно замыкания.
final class ActionItem: NSMenuItem {
    private let onClick: () -> Void

    init(_ title: String, symbol: String? = nil, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(title: title, action: #selector(click), keyEquivalent: "")
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func click() { onClick() }
}
