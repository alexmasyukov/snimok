import AppKit
import ScreenCaptureKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    static var underMouse: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }
}

enum CaptureError: LocalizedError {
    case noDisplay
    var errorDescription: String? { "Не нашёл экран для съёмки" }
}

@MainActor
enum Capture {
    /// Список экранов и окон запрашивается заранее: в момент нажатия это лишнее ожидание.
    private static var ready: SCShareableContent?

    static var knowsSelf: Bool { ready.map(contains) ?? false }

    private static func contains(_ content: SCShareableContent) -> Bool {
        content.applications.contains { $0.processID == ProcessInfo.processInfo.processIdentifier }
    }

    static func prepare() async {
        ready = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    /// Снимок экрана или его части. `rect` — в точках, от левого верхнего угла экрана.
    /// Окна из `hidden` в кадр не попадают, как и всё приложение при `hidingSelf`.
    static func image(of screen: NSScreen, rect: CGRect? = nil, hidingSelf: Bool = false,
                      hidden: Set<CGWindowID> = []) async throws -> CGImage {
        // Пока открыто своё обычное окно, список устаревает, и нужен свежий.
        let ownWindows = NSApp.windows.contains { $0.isVisible && $0.level.rawValue < NSWindow.Level.mainMenu.rawValue }
        // При запуске своих окон ещё нет, и приложения нет в списке: исключить оверлей по нему нельзя.
        if let ready, hidingSelf || !ownWindows, hidden.isEmpty && !hidingSelf || contains(ready),
           let image = try? await shoot(screen, rect: rect, content: ready, hidingSelf: hidingSelf, hidden: hidden) {
            return image
        }
        let fresh = try await list(withSelf: !hidden.isEmpty)
        return try await shoot(screen, rect: rect, content: fresh, hidingSelf: hidingSelf, hidden: hidden)
    }

    /// Свежий список. Только что показанное своё окно может дойти до системы на кадр позже, `withSelf` его дожидается.
    private static func list(withSelf: Bool) async throws -> SCShareableContent {
        var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        for _ in 0..<5 where withSelf && !contains(content) {
            try await Task.sleep(for: .milliseconds(20))
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        return content
    }

    /// Экран без окон приложения, и нынешних, и будущих. Нужно, чтобы хоть одно уже было показано.
    static func withoutSelf(_ screen: NSScreen) async throws -> SCContentFilter {
        let content = try await list(withSelf: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw CaptureError.noDisplay }
        let me = ProcessInfo.processInfo.processIdentifier
        return SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == me }, exceptingWindows: [])
    }

    private static func shoot(_ screen: NSScreen, rect: CGRect?, content: SCShareableContent, hidingSelf: Bool,
                              hidden: Set<CGWindowID>) async throws -> CGImage {
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else {
            throw CaptureError.noDisplay
        }
        let me = ProcessInfo.processInfo.processIdentifier
        let exclude = hidingSelf || !hidden.isEmpty
        // Прячем приложение целиком и возвращаем остальные его окна: так оверлей не попадёт
        // в кадр, даже если его ещё нет в списке. Своё меню и сообщения тоже не нужны.
        let visible = hidingSelf ? [] : content.windows.filter {
            $0.owningApplication?.processID == me && !hidden.contains($0.windowID)
                && $0.windowLayer < NSWindow.Level.popUpMenu.rawValue - 1
        }
        let filter = SCContentFilter(display: display,
                                     excludingApplications: exclude ? content.applications.filter { $0.processID == me } : [],
                                     exceptingWindows: exclude ? visible : [])
        let config = SCStreamConfiguration()
        let area = rect ?? CGRect(origin: .zero, size: screen.frame.size)
        config.sourceRect = area
        config.width = Int((area.width * screen.backingScaleFactor).rounded())
        config.height = Int((area.height * screen.backingScaleFactor).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

enum Output {
    /// Сколько пикселей готовой картинки приходится на точку экрана.
    static func scale(for screen: CGFloat) -> CGFloat { Settings.shared.downscaleRetina ? min(1, screen) : screen }

    /// Готовит картинку к копированию или сохранению: при включённой настройке убирает удвоение Retina.
    static func finalize(_ image: CGImage, scale: CGFloat) -> (image: CGImage, scale: CGFloat) {
        let target = self.scale(for: scale)
        guard target < scale else { return (image, scale) }
        let k = target / scale
        let w = max(1, Int((CGFloat(image.width) * k).rounded())), h = max(1, Int((CGFloat(image.height) * k).rounded()))
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (image, scale) }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage().map { ($0, target) } ?? (image, scale)
    }

    static func copy(_ image: CGImage, scale: CGFloat) {
        let board = NSPasteboard.general
        board.clearContents()
        if let data = png(image, scale: scale) { board.setData(data, forType: .png) }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Свободное имя с датой. Папка создаётся, если её нет.
    static func newFile(_ name: String, _ ext: String, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = name + " " + format.string(from: Date())
        var url = folder.appendingPathComponent(base + "." + ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    static func save(_ image: CGImage, scale: CGFloat, to folder: URL) throws -> URL {
        guard let data = png(image, scale: scale) else { throw CocoaError(.fileWriteUnknown) }
        let url = try newFile("Снимок", "png", in: folder)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }
}
