import SwiftUI

/// Содержимое окна настроек: переключатель и три вкладки.
struct SettingsView: View {
    /// Размер, при котором всё видно без прокрутки.
    static let size = CGSize(width: 440, height: 660)

    enum Tab: String, CaseIterable, Identifiable {
        case general = "Общие", shots = "Скриншоты", video = "Видео"
        var id: String { rawValue }
    }

    @ObservedObject var settings = Settings.shared
    @State var tab = Tab.general

    var body: some View {
        VStack(spacing: 0) {
            Picker("Раздел", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            Form {
                switch tab {
                case .general:
                    HotKeySettings(settings: settings)
                    GeneralSettings(settings: settings)
                case .shots: ShotSettings(settings: settings)
                case .video: VideoSettings(options: $settings.video, folder: $settings.videoFolder)
                }
            }
            .formStyle(.grouped)
        }
    }
}
