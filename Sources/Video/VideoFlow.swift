import AppKit

/// Видео от выбранной области до файла: кнопка «Начать запись» → запись → папка с готовым файлом.
@MainActor
final class VideoFlow {
    /// Запись началась или закончилась.
    var onRecording: ((Bool) -> Void)?
    private var prompt: RecordPrompt?
    private var recorder: Recorder?
    private var onQuit: (() -> Void)?

    var isRecording: Bool { recorder != nil }

    /// Отдаёт `false`, если останавливать нечего.
    func stop() -> Bool {
        recorder?.finish()
        return recorder != nil
    }

    /// Останавливает запись перед выходом и дожидается файла.
    func finish() async {
        guard let recorder else { return }
        await withCheckedContinuation { done in
            onQuit = { done.resume() }
            recorder.finish()
        }
    }

    /// Запись начинается только по кнопке, Enter или повторному хоткею. Без `area` пишется весь экран.
    func offer(_ screen: NSScreen, area: CGRect?) {
        if let area, min(area.width, area.height) < 64 { return Toast.error("Область слишком маленькая для записи") }
        prompt?.close()
        prompt = RecordPrompt(screen: screen, area: area, onStart: { [weak self] in
            self?.prompt = nil
            self?.record(screen, area)
        }, onCancel: { [weak self] in self?.prompt = nil })
    }

    /// Тот же хоткей второй раз начинает запись, а хоткей другой записи убирает кнопку и отдаёт `false`.
    func confirm(_ action: Action) -> Bool {
        guard let prompt else { return false }
        if prompt.action == action {
            prompt.start()
            return true
        }
        prompt.close()
        self.prompt = nil
        return false
    }

    private func record(_ screen: NSScreen, _ area: CGRect?) {
        let settings = Settings.shared
        recorder = Recorder(screen: screen, area: area, options: settings.video, folder: settings.videoFolder) { [weak self] in
            self?.show($0, interrupted: $1)
        }
        onRecording?(true)
    }

    private func show(_ result: Result<URL, Error>, interrupted: Error?) {
        recorder = nil
        onRecording?(false)
        switch result {
        case .success(let url) where interrupted == nil: Toast.show("Видео сохранено", detail: url.path)
        case .success: Toast.error("Запись прервалась, снятое сохранено", interrupted)
        case .failure(let error): Toast.error("Видео не записалось", error)
        }
        if let onQuit { return onQuit() }
        // Папка открывается с выделенным файлом.
        if case .success(let url) = result { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
