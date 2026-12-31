import AppKit
import os

/// Скриншот от хоткея до результата: оверлей → область → копирование, файл, текст, таблица, прокрутка или видео.
@MainActor
final class ShotFlow {
    private var overlay: Overlay?
    private var scroll: ScrollCapture?
    private let onVideoArea: (NSScreen, CGRect) -> Void
    private let log = Logger(subsystem: "local.snimok", category: "overlay")

    init(onVideoArea: @escaping (NSScreen, CGRect) -> Void) { self.onVideoArea = onVideoArea }

    var isPicking: Bool { overlay != nil }
    var isScrolling: Bool { scroll != nil }

    /// Повторный хоткей прокрутки — «готово», остальные во время неё не действуют.
    func continueScroll(_ action: Action) {
        if action == .scroll { scroll?.finish(save: true) }
    }

    func start(_ action: Action, pressed: Date) {
        Toast.hide()
        let shown = Overlay(screens: NSScreen.screens, mode: action.canvasMode, hint: action.hint,
                            selectAllOn: action == .screen ? .current : nil) { [weak self] in self?.handle($0, $1, $2, for: action) }
        overlay = shown
        CATransaction.flush()
        log.notice("overlay shown \(Self.ms(since: pressed)) ms after key press")
        DispatchQueue.main.async { shown.prepareToolbars() }
        if action == .table { TableFlow.prepare() }
        Task {
            do {
                try await shown.load()
                log.notice("screen captured \(Self.ms(since: pressed)) ms after key press")
                await Capture.prepare()
            } catch {
                guard overlay === shown else { return }
                close()
                Toast.error("Не удалось снять экран", error)
            }
        }
    }

    private func handle(_ command: CanvasCommand, _ canvas: Canvas, _ screen: NSScreen, for action: Action) {
        // Всё нужное забирается до закрытия: вместе с оверлеем пропадает и холст.
        let area = canvas.selection, scale = canvas.imageScale
        let image: CGImage? = switch command {
        case .cancel: nil
        case .picked, .ocr: canvas.croppedBase()
        case .copy, .save, .saveAs: canvas.render()
        }
        close()
        switch command {
        case .cancel: break
        case .ocr: image.map(TextFlow.copyText)
        case .picked:
            guard let area else { return }
            switch action {
            case .ocr: image.map(TextFlow.copyText)
            case .table: image.map(TableFlow.copyTable)
            case .scroll: startScroll(screen, area)
            case .video: onVideoArea(screen, area)
            case .area, .screen, .videoScreen: break
            }
        case .copy, .save, .saveAs:
            guard let image else { return Toast.error("Не удалось собрать картинку") }
            Exporter.export(image, scale: scale, command, sound: true)
        }
    }

    private func close() {
        overlay?.close()
        overlay = nil
        Toast.resumePreview()
    }

    private func startScroll(_ screen: NSScreen, _ area: CGRect) {
        guard area.width >= 64, area.height >= 100 else { return Toast.error("Область слишком маленькая для прокрутки") }
        Toast.hide()
        scroll = ScrollCapture(screen: screen, area: area) { [weak self] image in
            self?.scroll = nil
            Toast.resumePreview()
            guard let image else { return }
            Settings.shared.shutter.play()
            DocumentWindow.open(image, scale: screen.backingScaleFactor)
        }
    }

    private static func ms(since start: Date) -> Int { Int(Date().timeIntervalSince(start) * 1000) }
}
