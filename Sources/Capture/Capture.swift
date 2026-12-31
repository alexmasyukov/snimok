import AppKit
import ScreenCaptureKit

enum CaptureError: LocalizedError {
    case noDisplay
    var errorDescription: String? { "Не нашёл экран для съёмки" }
}

/// Съёмка экрана через ScreenCaptureKit.
@MainActor
enum Capture {
    /// Что из своих окон попадёт в кадр.
    enum OwnWindows {
        case visible
        /// Все, кроме этих. Своё меню и сообщения тоже прячутся.
        case hiding(Set<CGWindowID>)
        case hidden

        /// Чтобы вернуть в кадр остальные свои окна, в списке должны быть и они.
        fileprivate var needsSelf: Bool { if case .hiding = self { true } else { false } }
    }

    /// Список экранов и окон запрашивается заранее: в момент нажатия это лишнее ожидание.
    private static var ready: SCShareableContent?
    private static let me = ProcessInfo.processInfo.processIdentifier

    static var knowsSelf: Bool { ready.map(contains) ?? false }

    static func prepare() async { ready = try? await list() }

    /// Снимок экрана или его части. `rect` — в точках, от левого верхнего угла экрана.
    static func image(of screen: NSScreen, rect: CGRect? = nil, own: OwnWindows = .visible) async throws -> CGImage {
        if let ready, isFresh(ready, for: own), let image = try? await shoot(screen, rect, ready, own) { return image }
        return try await shoot(screen, rect, try await list(withSelf: own.needsSelf), own)
    }

    /// Экран без окон приложения, и нынешних, и будущих. Нужно, чтобы хоть одно уже было показано.
    static func withoutSelf(_ screen: NSScreen) async throws -> SCContentFilter {
        try filter(screen, try await list(withSelf: true), .hidden)
    }

    /// Годится ли список, полученный заранее.
    private static func isFresh(_ content: SCShareableContent, for own: OwnWindows) -> Bool {
        // Пока открыто своё обычное окно, список устаревает.
        let ownWindows = NSApp.windows.contains { $0.isVisible && $0.level.rawValue < NSWindow.Level.mainMenu.rawValue }
        return switch own {
        case .visible: !ownWindows
        // При запуске своих окон ещё нет, и приложения нет в списке: исключить оверлей по нему нельзя.
        case .hiding: !ownWindows && contains(content)
        case .hidden: contains(content)
        }
    }

    private static func contains(_ content: SCShareableContent) -> Bool {
        content.applications.contains { $0.processID == me }
    }

    /// Только что показанное своё окно может дойти до системы на кадр позже, `withSelf` его дожидается.
    private static func list(withSelf: Bool = false) async throws -> SCShareableContent {
        var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        for _ in 0..<5 where withSelf && !contains(content) {
            try await Task.sleep(for: .milliseconds(20))
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        return content
    }

    private static func filter(_ screen: NSScreen, _ content: SCShareableContent, _ own: OwnWindows) throws -> SCContentFilter {
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw CaptureError.noDisplay }
        let app = content.applications.filter { $0.processID == me }
        switch own {
        case .visible: return SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        case .hidden: return SCContentFilter(display: display, excludingApplications: app, exceptingWindows: [])
        case .hiding(let hidden):
            // Прячем приложение целиком и возвращаем остальные его окна: так оверлей не попадёт
            // в кадр, даже если его ещё нет в списке.
            let others = content.windows.filter {
                $0.owningApplication?.processID == me && !hidden.contains($0.windowID)
                    && $0.windowLayer < NSWindow.Level.popUpMenu.rawValue - 1
            }
            return SCContentFilter(display: display, excludingApplications: app, exceptingWindows: others)
        }
    }

    private static func shoot(_ screen: NSScreen, _ rect: CGRect?, _ content: SCShareableContent, _ own: OwnWindows) async throws -> CGImage {
        let area = rect ?? CGRect(origin: .zero, size: screen.frame.size), scale = screen.backingScaleFactor
        // Если край области попал на половину точки, система сжимает снимок и он выходит мутным.
        // Поэтому снимается целое число точек, а лишний пиксель срезается.
        let whole = area.integral
        let config = SCStreamConfiguration()
        config.sourceRect = whole
        config.width = Int((whole.width * scale).rounded())
        config.height = Int((whole.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter: try filter(screen, content, own), configuration: config)
        guard whole != area else { return image }
        return image.cropping(to: CGRect(x: ((area.minX - whole.minX) * scale).rounded(), y: ((area.minY - whole.minY) * scale).rounded(),
                                         width: (area.width * scale).rounded(), height: (area.height * scale).rounded())) ?? image
    }
}
