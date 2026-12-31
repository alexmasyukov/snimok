import SwiftUI

/// Горячие клавиши: выбор раскладки, а клик по сочетанию ждёт новое.
struct HotKeySettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var recorder = HotKeyRecorder.shared

    var body: some View {
        Section("Горячие клавиши") {
            Picker("Раскладка", selection: $settings.hotKeyLayout) {
                ForEach(HotKeyLayout.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: settings.hotKeyLayout) { recorder.apply() }
            ForEach(Action.allCases) { action in
                LabeledContent(action.title) {
                    Button(recorder.recording == action ? "Нажми сочетание…" : settings.hotKey(for: action).title) {
                        recorder.toggle(action)
                    }
                    .frame(minWidth: 140, alignment: .trailing)
                }
            }
            if !recorder.note.isEmpty { Text(recorder.note).foregroundStyle(.orange).font(.callout) }
        }
        .onDisappear { recorder.stop() }
    }
}
