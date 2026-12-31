import AppKit
import os
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tray: Tray?
    private let settings = SettingsWindow()
    private var overlay: Overlay?
    private var scroll: ScrollCapture?
    private var prompt: RecordPrompt?
    private var recorder: Recorder?
    private var quitting = false
    private var documents: [DocumentWindow] = []
    /// Без этого macOS усыпляет фоновое приложение, и оно отвечает на хоткей с задержкой.
    private let awake = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Ждёт горячие клавиши")
    private let log = Logger(subsystem: "local.snimok", category: "overlay")

    func applicationDidFinishLaunching(_ notification: Notification) {
        Dock.apply()
        tray = Tray(onAction: { [weak self] in self?.run($0) }, onSettings: { [weak self] in self?.openSettings() })
        HotKeyCenter.shared.handler = { [weak self] in self?.run($0, pressed: $1) }
        HotKeyCenter.shared.registerAll()
        if !HotKeyCenter.shared.failed.isEmpty {
            Toast.error("Часть хоткеев занята, поменяй их в настройках")
        }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        DispatchQueue.global(qos: .utility).async { OCR.warmUp() }
        Task { @MainActor in
            guard CGPreflightScreenCaptureAccess() else { return }
            await Capture.prepare()
            Overlay.warmUp()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in
            Task { @MainActor in if CGPreflightScreenCaptureAccess() { await Capture.prepare() } }
        }
    }

    /// Клик по значку в Dock или повторный запуск из Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let document = documents.last { document.window.comeForward() } else { openSettings() }
        return false
    }

    @objc func openSettings() { settings.show() }

    // MARK: Съёмка

    func run(_ action: Action, pressed: Date = Date()) {
        if let scroll {
            // Повторный хоткей во время прокрутки — «готово».
            if action == .scroll { scroll.finish(save: true) }
            return
        }
        // Любой хоткей записи останавливает её, а скриншоты во время записи работают как обычно.
        if let recorder, action.isVideo { return recorder.finish() }
        if let prompt, action.isVideo {
            if action == .video { return prompt.start() }
            prompt.close()
            self.prompt = nil
        }
        guard overlay == nil else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForAccess() }
        Toast.hide()
        if action == .videoScreen { return record(NSScreen.underMouse ?? NSScreen.screens[0], nil) }
        show(action)
        CATransaction.flush()
        log.notice("overlay shown \(Self.ms(pressed)) ms after key press")
        guard let shown = overlay else { return }
        DispatchQueue.main.async { shown.prepareToolbars() }
        Task { @MainActor in
            do {
                try await shown.load()
                log.notice("screen captured \(Self.ms(pressed)) ms after key press")
                await Capture.prepare()
            } catch {
                guard overlay === shown else { return }
                closeOverlay()
                Toast.error("Не удалось снять экран", error)
            }
        }
    }

    private static func ms(_ since: Date) -> Int { Int(Date().timeIntervalSince(since) * 1000) }

    private func show(_ action: Action) {
        let hint = switch action {
        case .area: "Выдели область. Esc — отмена"
        case .screen: ""
        case .scroll: "Выдели область, которую будешь прокручивать"
        case .ocr: "Выдели текст, он сразу попадёт в буфер"
        case .video, .videoScreen: "Выдели область для записи"
        }
        overlay = Overlay(screens: NSScreen.screens, mode: action == .area || action == .screen ? .edit : .pick, hint: hint,
                          selectAllOn: action == .screen ? NSScreen.underMouse : nil) { [weak self] command, canvas, screen in
            guard let self else { return }
            switch command {
            case .cancel: closeOverlay()
            case .picked:
                let crop = canvas.croppedBase(), rect = canvas.selection
                closeOverlay()
                if action == .ocr, let crop { recognize(crop) }
                if action == .scroll, let rect { startScroll(screen, rect) }
                if action == .video, let rect { offerRecording(screen, rect) }
            case .ocr:
                let crop = canvas.croppedBase()
                closeOverlay()
                if let crop { recognize(crop) }
            case .copy, .save, .saveAs:
                let image = canvas.render(), scale = canvas.imageScale
                closeOverlay()
                if let image { if output(command, image, scale) { Settings.shared.shutter.play() } } else { Toast.error("Не удалось собрать картинку") }
            }
        }
    }

    private func closeOverlay() {
        overlay?.close()
        overlay = nil
        Toast.resumePreview()
    }

    private func startScroll(_ screen: NSScreen, _ rect: CGRect) {
        guard rect.width >= 64, rect.height >= 100 else {
            return Toast.error("Область слишком маленькая для прокрутки")
        }
        Toast.hide()
        scroll = ScrollCapture(screen: screen, rect: rect) { [weak self] image in
            guard let self else { return }
            scroll = nil
            Toast.resumePreview()
            guard let image else { return }
            Settings.shared.shutter.play()
            openDocument(image, scale: screen.backingScaleFactor)
        }
    }

    /// Запись области начинается только по кнопке, Enter или повторному хоткею.
    private func offerRecording(_ screen: NSScreen, _ rect: CGRect) {
        guard min(rect.width, rect.height) >= 64 else { return Toast.error("Область слишком маленькая для записи") }
        prompt = RecordPrompt(screen: screen, rect: rect, onStart: { [weak self] in
            self?.prompt = nil
            self?.record(screen, rect)
        }, onCancel: { [weak self] in self?.prompt = nil })
    }

    private func record(_ screen: NSScreen, _ rect: CGRect?) {
        tray?.isRecording = true
        recorder = Recorder(screen: screen, rect: rect, options: Settings.shared.video, folder: Settings.shared.videoFolder) { [weak self] result, interrupted in
            guard let self else { return }
            recorder = nil
            tray?.isRecording = false
            switch result {
            case .success(let url) where interrupted == nil: Toast.show("Видео сохранено", detail: url.path)
            case .success: Toast.error("Запись прервалась, снятое сохранено", interrupted)
            case .failure(let error): Toast.error("Видео не записалось", error)
            }
            // Папка открывается с выделенным файлом.
            if !quitting, case .success(let url) = result { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            if quitting { NSApp.reply(toApplicationShouldTerminate: true) }
        }
    }

    /// Выход посреди записи сначала дописывает файл.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder else { return .terminateNow }
        quitting = true
        recorder.finish()
        return .terminateLater
    }

    private func openDocument(_ image: CGImage, scale: CGFloat) {
        documents.append(DocumentWindow(image: image, scale: scale, onCommand: { [weak self] command, canvas, doc in
            guard let self else { return }
            switch command {
            case .cancel: doc.window.close()
            case .ocr: canvas.croppedBase().map(self.recognize)
            case .picked: break
            case .copy, .save, .saveAs: if let image = canvas.render() { output(command, image, scale) }
            }
        }, onClose: { [weak self] doc in self?.documents.removeAll { $0 === doc } }))
    }

    /// Отдаёт `true`, если картинка скопирована или сохранена.
    @discardableResult
    private func output(_ command: CanvasCommand, _ original: CGImage, _ originalScale: CGFloat) -> Bool {
        let (image, scale) = Output.finalize(original, scale: originalScale)
        do {
            if command == .copy {
                Output.copy(image, scale: scale)
                Toast.show("Скопировано")
            } else if command == .save {
                let url = try Output.save(image, scale: scale, to: Settings.shared.folder)
                Toast.show("Сохранено", detail: url.path)
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                panel.nameFieldStringValue = "Снимок.png"
                NSApp.activate(ignoringOtherApps: true)
                guard panel.runModal() == .OK, let url = panel.url,
                      let data = Output.png(image, scale: scale) else { return false }
                try data.write(to: url)
                Toast.show("Сохранено", detail: url.path)
            }
            return true
        } catch {
            Toast.error("Не удалось сохранить", error)
            return false
        }
    }

    private func recognize(_ image: CGImage) {
        Task { @MainActor in
            let notice = Task { @MainActor in
                try await Task.sleep(for: .seconds(1))
                Toast.show("Распознаю…", detail: "Первый раз после установки или обновления это может занять минуту-полторы. Текст сам попадёт в буфер.",
                           symbol: "hourglass", seconds: 120)
            }
            defer { notice.cancel() }
            do {
                let text = try await Task.detached(priority: .userInitiated) { try OCR.recognize(image) }.value
                notice.cancel()
                if text.isEmpty {
                    Toast.show("Текст не распознан", symbol: "text.magnifyingglass")
                } else {
                    Output.copy(text)
                    Toast.show("Текст распознан")
                }
            } catch {
                Toast.error("Текст не распознан", error)
            }
        }
    }

    private func askForAccess() {
        CGRequestScreenCaptureAccess()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Нужен доступ к записи экрана"
        alert.informativeText = "Включи «Снимок» в Системных настройках: Конфиденциальность и безопасность → Запись экрана. Потом перезапусти приложение."
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Позже")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }
}
