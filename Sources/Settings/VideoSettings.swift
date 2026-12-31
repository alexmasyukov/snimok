import SwiftUI

/// Вкладка «Видео» в настройках.
struct VideoSettings: View {
    @Binding var options: VideoOptions
    @Binding var folder: URL

    var body: some View {
        Section("Сохранение") {
            FolderRow(folder: $folder)
            Picker("Формат", selection: $options.format) {
                ForEach(VideoOptions.Format.allCases) { Text($0.rawValue.uppercased()).tag($0) }
            }
            Picker("Кодек", selection: $options.codec) {
                ForEach(VideoOptions.Codec.allCases) { Text($0.title).tag($0) }
            }
        }
        Section("Качество") {
            Picker("Качество", selection: $options.quality) {
                ForEach(VideoOptions.Quality.allCases) { Text($0.title).tag($0) }
            }
            .help("Низкое пишет без удвоения Retina: пикселей по ширине и высоте вдвое меньше")
            Picker("Кадров в секунду", selection: $options.fps) {
                ForEach([30, 60], id: \.self) { Text("\($0)").tag($0) }
            }
        }
        Section("Что записывать") {
            Toggle("Показывать курсор", isOn: $options.showsCursor)
            Toggle("Показывать щелчки", isOn: $options.showsClicks)
                .help("Кружок вокруг курсора в момент нажатия")
            Toggle("Записывать системный звук", isOn: $options.systemAudio)
        }
    }
}
