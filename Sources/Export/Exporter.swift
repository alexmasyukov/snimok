import AppKit

/// Отдаёт картинку пользователю. Кодирование идёт в фоне: редактор закрывается сразу, не дожидаясь файла.
@MainActor
enum Exporter {
    private enum Target {
        case clipboard, folder(URL), file(URL)
    }

    /// Картинки отдаются по очереди, чтобы в буфере осталась последняя.
    private static var queue: Task<Void, Never>?
    private static var waiting = 0

    static var isBusy: Bool { waiting > 0 }
    static func finish() async { await queue?.value }

    static func export(_ image: CGImage, scale: CGFloat, _ command: CanvasCommand, sound: Bool = false) {
        guard let target = target(for: command) else { return }
        let finalScale = Output.scale(for: scale), previous = queue
        waiting += 1
        queue = Task {
            defer { waiting -= 1 }
            await previous?.value
            do {
                let (png, url) = try await Task.detached(priority: .userInitiated) {
                    guard let png = Output.png(Output.resize(image, from: scale, to: finalScale), scale: finalScale) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    switch target {
                    case .clipboard: return (png, URL?.none)
                    case .folder(let folder): return (png, try Output.save(png: png, to: folder))
                    case .file(let url):
                        try png.write(to: url)
                        return (png, url)
                    }
                }.value
                if let url {
                    Toast.show("Сохранено", detail: url.path)
                } else {
                    Output.copy(png: png)
                    Toast.show("Скопировано")
                }
                if sound { Settings.shared.shutter.play() }
            } catch {
                Toast.error("Не удалось сохранить", error)
            }
        }
    }

    private static func target(for command: CanvasCommand) -> Target? {
        switch command {
        case .copy: return .clipboard
        case .save: return .folder(Settings.shared.folder)
        case .saveAs:
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Снимок.png"
            NSApp.activate(ignoringOtherApps: true)
            return panel.runModal() == .OK ? panel.url.map(Target.file) : nil
        case .ocr, .cancel, .picked: return nil
        }
    }
}
