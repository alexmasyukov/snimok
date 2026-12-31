import AppKit

/// Запуск и выход приложения, раздача хоткеев и команд меню.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsWindow()
    private let video = VideoFlow()
    private lazy var shots = ShotFlow(onVideoArea: { [video] in video.offer($0, area: $1) })
    private var tray: Tray?
    /// Без этого macOS усыпляет фоновое приложение, и оно отвечает на хоткей с задержкой.
    private let awake = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Ждёт горячие клавиши")

    func applicationDidFinishLaunching(_ notification: Notification) {
        Dock.apply()
        let tray = Tray(onAction: { [weak self] in self?.run($0) }, onSettings: { [weak self] in self?.openSettings() })
        self.tray = tray
        video.onRecording = { tray.isRecording = $0 }
        HotKeyCenter.shared.handler = { [weak self] in self?.run($0, pressed: $1) }
        HotKeyCenter.shared.registerAll()
        if !HotKeyCenter.shared.refused.isEmpty {
            Toast.error("Часть хоткеев занята, поменяй их в настройках")
        }
        ScreenAccess.request()
        warmUp()
    }

    /// Готовит заранее всё, чего иначе ждал бы первый снимок.
    private func warmUp() {
        Task.detached(priority: .utility) { Recognizer.warmUp() }
        if ScreenAccess.isGranted { Overlay.warmUp() }
        prepareCapture()
        NotificationCenter.default.addObserver(self, selector: #selector(prepareCapture),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func prepareCapture() {
        guard ScreenAccess.isGranted else { return }
        Task { await Capture.prepare() }
    }

    private func run(_ action: Action, pressed: Date = Date()) {
        if shots.isScrolling { return shots.continueScroll(action) }
        // Любой хоткей записи останавливает её, а скриншоты во время записи работают как обычно.
        if action.isVideo, video.stop() { return }
        guard !shots.isPicking else { return }
        if action.isVideo, video.confirm(action) { return }
        if action == .table, !TableFlow.isSupported { return Toast.error("Таблицы распознаются начиная с macOS 26") }
        guard ScreenAccess.check() else { return }
        if action == .videoScreen { video.offer(.current, area: nil) } else { shots.start(action, pressed: pressed) }
    }

    @objc func openSettings() { settings.show() }

    /// Клик по значку в Dock или повторный запуск из Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let document = DocumentWindow.opened.last { document.window.comeForward() } else { openSettings() }
        return false
    }

    /// Выход посреди записи или сохранения сначала дописывает файл.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard video.isRecording || Exporter.isBusy else { return .terminateNow }
        Task {
            await video.finish()
            await Exporter.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
