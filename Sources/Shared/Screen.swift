import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    static var underMouse: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }

    /// Экран, на котором сейчас работает пользователь.
    static var current: NSScreen { underMouse ?? screens[0] }

    /// Прямоугольник от левого верхнего угла экрана — в общих координатах macOS, где ноль снизу.
    func global(_ r: CGRect) -> CGRect {
        CGRect(x: frame.minX + r.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
    }
}
