import AppKit

/// Сравнение картинок в проверках.
extension CGImage {
    /// Байты RGBA построчно.
    var rgba: [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes {
            CGContext.bitmap(width, height, data: $0.baseAddress, bytesPerRow: width * 4)!
                .draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return out
    }

    /// Доля байтов, которые отличаются больше чем на `threshold`. У картинок разного размера — всё.
    func difference(from other: CGImage, over threshold: Int = 40) -> Double {
        guard width == other.width, height == other.height else { return 1 }
        let a = rgba, b = other.rgba
        var bad = 0
        for i in a.indices where abs(Int(a[i]) - Int(b[i])) > threshold { bad += 1 }
        return Double(bad) / Double(a.count)
    }

    /// Средняя яркость, 0…255.
    var brightness: Double {
        let px = rgba
        return Double(stride(from: 1, to: px.count, by: 4).reduce(0) { $0 + Int(px[$1]) }) / Double(max(1, width * height))
    }

    func write(to url: URL, scale: CGFloat = 2) { try? Output.png(self, scale: scale)?.write(to: url) }
}

extension NSView {
    /// Снимок вида в файл, как его рисует AppKit.
    func write(_ part: CGRect? = nil, to url: URL) {
        let part = part ?? bounds
        guard let rep = bitmapImageRepForCachingDisplay(in: part) else { return }
        cacheDisplay(in: part, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Все вложенные виды нужного типа. Внутрь найденных не заглядывает.
    func all<T: NSView>(_ type: T.Type) -> [T] { subviews.flatMap { ($0 as? T).map { [$0] } ?? $0.all(type) } }
}

@MainActor
extension NSEvent {
    static func mouse(_ type: EventType, at p: CGPoint, in window: NSWindow, _ flags: ModifierFlags = []) -> NSEvent {
        mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    static func key(_ code: Int, _ characters: String, in window: NSWindow, _ flags: ModifierFlags = []) -> NSEvent {
        keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                 characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }
}
