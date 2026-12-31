import AppKit
import Carbon.HIToolbox
import Combine

/// Меняет горячие клавиши: ждёт новое сочетание, проверяет его и сразу включает.
@MainActor
final class HotKeyRecorder: ObservableObject {
    static let shared = HotKeyRecorder()
    /// Для чего сейчас ждём сочетание.
    @Published private(set) var recording: Action?
    /// Почему сочетание не подошло.
    @Published private(set) var note = ""
    private var monitor: Any?
    private var leaving: AnyCancellable?

    func toggle(_ action: Action) { recording == action ? stop() : start(action) }

    func start(_ action: Action) {
        stop()
        note = ""
        recording = action
        // Иначе нажатие уже занятого сочетания сработало бы, а не записалось.
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.take(event)
            return nil
        }
        // Окно закрыли или ушли в другую программу: иначе хоткеи так и остались бы выключенными.
        leaving = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification).sink { [weak self] _ in self?.stop() }
    }

    func take(_ event: NSEvent) {
        guard let action = recording else { return }
        if event.keyCode == kVK_Escape { return stop() }
        let settings = Settings.shared
        guard let key = HotKey(event: event) else { return note = "Нужно сочетание с ⌘, ⌥ или ⌃" }
        if let other = Action.allCases.first(where: { $0 != action && settings.hotKey(for: $0) == key }) {
            return note = "\(key.title) уже занято: «\(other.title)»"
        }
        settings.setHotKey(key, for: action)
        stop()
    }

    func stop() {
        guard recording != nil else { return }
        recording = nil
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        leaving = nil
        apply()
    }

    /// Включает сочетания из настроек, например после смены раскладки.
    func apply() {
        stop()
        HotKeyCenter.shared.registerAll()
        let refused = HotKeyCenter.shared.refused.map(\.title)
        note = refused.isEmpty ? "" : "Система не отдала \(refused.joined(separator: ", ")), выбери другое"
    }
}
