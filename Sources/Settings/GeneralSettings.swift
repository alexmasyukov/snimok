import ServiceManagement
import SwiftUI

/// Уведомления, значок в Dock и автозапуск.
struct GeneralSettings: View {
    @ObservedObject var settings: Settings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var note = ""

    var body: some View {
        Section("Уведомления") {
            LabeledContent {
                PlacePicker(place: $settings.toastPlace)
            } label: {
                Text("Где показывать")
                Text(settings.toastPlace.title)
            }
        }
        Section {
            Toggle("Скрывать значок из Dock", isOn: $settings.hidesDockIcon)
                .help("Значок остаётся только в строке меню")
                .onChange(of: settings.hidesDockIcon) { _, hidden in Dock.apply(hidden: hidden) }
            Toggle("Запускать при входе в систему", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
            if !note.isEmpty { Text(note).foregroundStyle(.orange).font(.callout) }
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            note = "Автозапуск не изменился: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
