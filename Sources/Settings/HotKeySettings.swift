import AppKit
import SwiftUI

/// Горячие клавиши: выбор раскладки, а клик по сочетанию ждёт новое.
struct HotKeySettings: View {
    @ObservedObject var settings: Settings
    @State private var recording: Action?
    @State private var monitor: Any?
    @State private var note = ""

    var body: some View {
        Section("Горячие клавиши") {
            Picker("Раскладка", selection: $settings.hotKeyLayout) {
                ForEach(HotKeyLayout.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: settings.hotKeyLayout) { applyLayout() }
            ForEach(Action.allCases) { action in
                LabeledContent(action.title) {
                    Button(recording == action ? "Нажми сочетание…" : settings.hotKey(for: action).title) {
                        recording == action ? stop() : start(action)
                    }
                    .frame(minWidth: 140, alignment: .trailing)
                }
            }
            if !note.isEmpty { Text(note).foregroundStyle(.orange).font(.callout) }
        }
        .onDisappear { stop() }
    }

    private func applyLayout() {
        stop()
        HotKeyCenter.shared.registerAll()
        let taken = Action.allCases.filter(HotKeyCenter.shared.failed.contains).map { settings.hotKey(for: $0).title }
        note = taken.isEmpty ? "" : "Система не отдала \(taken.joined(separator: ", ")), выбери другое"
    }

    private func start(_ action: Action) {
        stop()
        recording = action
        note = ""
        // Иначе нажатие уже занятого сочетания сработало бы, а не записалось.
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            take(event, for: action)
            return nil
        }
    }

    private func take(_ event: NSEvent, for action: Action) {
        if event.keyCode == 53 { return stop() } // Esc
        guard let key = HotKey(event: event) else {
            note = "Нужно сочетание с ⌘, ⌥ или ⌃"
            return
        }
        if let other = Action.allCases.first(where: { $0 != action && settings.hotKey(for: $0) == key }) {
            note = "\(key.title) уже занято: «\(other.title)»"
            return
        }
        settings.setHotKey(key, for: action)
        stop()
        if HotKeyCenter.shared.failed.contains(action) {
            note = "Система не отдала \(key.title), выбери другое"
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard recording != nil else { return }
        recording = nil
        HotKeyCenter.shared.registerAll()
    }
}
