import AppKit

/// Область для видео выбрана, но запись ещё не идёт: можно подготовить экран и нажать «Начать запись».
final class RecordPrompt: NSObject {
    private(set) var region: RegionPanels?
    private let onStart: () -> Void
    private let onCancel: () -> Void

    init(screen: NSScreen, rect: CGRect, onStart: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.onStart = onStart
        self.onCancel = onCancel
        super.init()
        let start = NSButton(title: "Начать запись", target: self, action: #selector(startTap))
        start.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.systemRed]))
        start.imagePosition = .imageLeading
        start.keyEquivalent = "\r"
        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancelTap))
        cancel.keyEquivalent = "\u{1b}"
        let size = NSTextField(labelWithString: "\(Int(rect.width)) × \(Int(rect.height))")
        region = RegionPanels(screen: screen, rect: rect, color: .systemRed, status: size, width: 92, views: [size, cancel, start])
        region?.controls.makeKey()
    }

    func close() {
        region?.close()
        region = nil
    }

    func start() {
        guard region != nil else { return }
        close()
        onStart()
    }

    @objc private func startTap() { start() }
    @objc private func cancelTap() {
        close()
        onCancel()
    }
}
