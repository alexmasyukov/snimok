import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var overlay: Overlay?
    private var scroll: ScrollCapture?
    private var documents: [DocumentWindow] = []
    private(set) var settingsWindow: NSWindow?
    /// Без этого macOS усыпляет фоновое приложение, и оно отвечает на хоткей с задержкой.
    private let awake = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Ждёт горячие клавиши")
    private let log = Logger(subsystem: "local.snimok", category: "overlay")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Снимок")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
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

    // Меню собирается при каждом открытии, чтобы сочетания были свежими.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for action in Action.allCases {
            let item = add(menu, action.title, #selector(menuAction))
            item.representedObject = action.rawValue
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            let title = NSMutableAttributedString(string: action.title)
            title.append(NSAttributedString(string: "   " + Settings.shared.hotKey(for: action).title,
                                            attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
            item.attributedTitle = title
        }
        menu.addItem(.separator())
        add(menu, "Открыть папку со снимками", #selector(openFolder))
        add(menu, "Настройки…", #selector(openSettings))
        menu.addItem(.separator())
        add(menu, "Выйти", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = Action(rawValue: raw) else { return }
        run(action)
    }

    @objc private func openFolder() {
        let folder = Settings.shared.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Настройки"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        settingsWindow?.comeForward()
        Toast.isPreviewing = true
    }

    func windowWillClose(_ notification: Notification) { Toast.isPreviewing = false }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Съёмка

    func run(_ action: Action, pressed: Date = Date()) {
        if let scroll {
            // Повторный хоткей во время прокрутки — «готово».
            if action == .scroll { scroll.finish(save: true) }
            return
        }
        guard overlay == nil else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForAccess() }
        Toast.hide()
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
            case .ocr:
                let crop = canvas.croppedBase()
                closeOverlay()
                if let crop { recognize(crop) }
            case .copy, .save, .saveAs:
                let image = canvas.render(), scale = canvas.imageScale
                closeOverlay()
                if let image { output(command, image, scale) } else { Toast.error("Не удалось собрать картинку") }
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
            if let image { openDocument(image, scale: screen.backingScaleFactor) }
        }
    }

    private func openDocument(_ image: CGImage, scale: CGFloat) {
        documents.append(DocumentWindow(image: image, scale: scale, onCommand: { [weak self] command, canvas, doc in
            guard let self else { return }
            switch command {
            case .cancel: doc.window.close()
            case .ocr: canvas.croppedBase().map(self.recognize)
            case .picked: break
            case .copy, .save, .saveAs: canvas.render().map { self.output(command, $0, scale) }
            }
        }, onClose: { [weak self] doc in self?.documents.removeAll { $0 === doc } }))
    }

    private func output(_ command: CanvasCommand, _ original: CGImage, _ originalScale: CGFloat) {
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
                      let data = Output.png(image, scale: scale) else { return }
                try data.write(to: url)
                Toast.show("Сохранено", detail: url.path)
            }
        } catch {
            Toast.error("Не удалось сохранить", error)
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

extension NSWindow {
    /// Показывает окно поверх чужих. Обычной активации macOS может отказать приложению без значка в Dock,
    /// и тогда окно открывается позади остальных.
    func comeForward() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
