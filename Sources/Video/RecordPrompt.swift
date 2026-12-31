import AppKit

/// Запись выбрана, но ещё не идёт: можно подготовить экран и нажать «Начать запись».
@MainActor
final class RecordPrompt {
    /// Хоткей, который её вызвал. Он же и начинает.
    let action: Action
    private(set) var region: RegionPanels?
    private let onStart: () -> Void

    /// Без `area` речь о всём экране.
    init(screen: NSScreen, area: CGRect?, onStart: @escaping () -> Void, onCancel: @escaping () -> Void) {
        action = area == nil ? .videoScreen : .video
        self.onStart = onStart
        let dot = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.systemRed]))
        region = RegionPanels(screen: screen, area: area, color: .systemRed,
                              text: area.map { "\(Int($0.width)) × \(Int($0.height))" } ?? "Весь экран", width: 92, buttons: [
            ActionButton("Отмена", key: "\u{1b}") { [weak self] in
                self?.close()
                onCancel()
            },
            ActionButton("Начать запись", key: "\r", icon: dot) { [weak self] in self?.start() },
        ])
        region?.controls.makeKey()
    }

    func start() {
        guard region != nil else { return }
        close()
        onStart()
    }

    func close() {
        region?.close()
        region = nil
    }
}
