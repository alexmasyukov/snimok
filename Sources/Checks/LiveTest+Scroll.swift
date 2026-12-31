import AppKit

/// Прокрутка настоящего окна.
extension LiveTest {
    /// Прокрутка своего окна шагами и склейка настоящих кадров.
    func stitching(_ screen: NSScreen, rect: CGRect, first: CGImage, page: NSView, in scroll: NSScrollView) async throws {
        let size = rect.size, scale = screen.backingScaleFactor
        let stitcher = Stitcher()
        var y: CGFloat = 0, lost = 0, drift: [String] = []
        if stitcher.add(first) == .lost { lost += 1 }
        while y < 1200 {
            y = min(y + 90, 1200)
            page.scroll(CGPoint(x: 0, y: y))
            try await Task.sleep(for: .milliseconds(80))
            let frame = try await Capture.image(of: screen, rect: rect)
            if stitcher.add(frame) == .lost { lost += 1 }
            let real = Int(scroll.contentView.bounds.minY * scale) + Int(size.height * scale)
            if stitcher.totalHeight != real { drift.append("y=\(y): \(stitcher.totalHeight) вместо \(real)") }
        }
        try await Task.sleep(for: .milliseconds(200))
        _ = stitcher.add(try await Capture.image(of: screen, rect: rect))
        let long = stitcher.result()
        // Система может не докрутить до самого конца, поэтому сверяемся с её фактическим положением.
        let expected = Int((scroll.contentView.bounds.minY + size.height) * scale)
        check("прокрутка", long?.height == expected && lost == 0 && drift.isEmpty, "высота \(long?.height ?? 0) из \(expected), положение \(scroll.contentView.bounds), потеряно \(lost), расхождения: \(drift)")
    }

    /// Длинная страница с разными строками.
    final class Page: NSView {
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()
            for i in 0..<53 { SelfTest.write("Строка \(i) проверка Save \(i * 7919 % 1000)", 20, 8 + CGFloat(i) * 30) }
        }
    }
}
