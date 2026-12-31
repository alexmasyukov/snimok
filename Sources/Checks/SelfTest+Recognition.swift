import AppKit
import CoreImage

/// Короткий текст и коды: всё, что распознавание различает само.
extension SelfTest {
    private static func recognize(_ image: CGImage) -> Recognition? { try? Recognizer.recognize(image) }

    // MARK: Короткий текст

    static func shortText() {
        var wrong: [String] = [], total = 0
        for size in [11, 15] as [CGFloat] { for dark in [false, true] {
            for text in (0...9).map(String.init) + ["12", "7%", "-5", "1,5", "да"] {
                total += 1
                let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
                let image = page(CGSize(width: ceil(width) + 8, height: size + 10), dark: dark) { write(text, 4, 3, size: size, color: $0) }
                let got = recognize(image)
                if got != .text(text) { wrong.append("\(text) → \(got.map { "\($0)" } ?? "ошибка")") }
            }
        } }
        check("одна цифра или пара букв читается", wrong.isEmpty, "\(total - wrong.count) из \(total) \(wrong)")
        let image = picture(of: sums, .ruled, columns: [110, 110, 110, 110, 110])
        let raw = Prepared(image, scale: Prepared.scale(for: image)).flatMap { try? OCR.pass($0.image) } ?? []
        let started = Date(), numbers = ((try? OCR.recognize(image)) ?? []).map(\.text), expected = Set(sums.joined())
        let took = Int(Date().timeIntervalSince(started) * 1000)
        let spoiled = raw.indices.filter { OCR.hasForeignLetters(raw[$0].text) }
        // Изредка движок молча теряет цифру. По буквам этого не увидеть, поэтому такие числа только печатаются.
        check("чужие буквы в суммах исправлены", numbers.count == raw.count && !spoiled.isEmpty && spoiled.allSatisfy { expected.contains(numbers[$0]) },
              "\(took) мс, движок испортил \(spoiled.count) из \(raw.count), осталось неверных: \(numbers.filter { !expected.contains($0) })")

        let icons = ["checkmark", "star.fill", "gearshape", "arrow.up.right", "folder", "xmark", "circle", "heart", "ellipsis", "trash"].map { name in
            page(CGSize(width: 40, height: 40)) { _ in
                NSImage(systemSymbolName: name, accessibilityDescription: nil)?.draw(in: CGRect(x: 8, y: 8, width: 24, height: 24))
            }
        }
        let photo = page(CGSize(width: 200, height: 150)) { _ in
            NSGradient(colors: [.systemBlue, .systemPink, .systemYellow])?.draw(in: CGRect(x: 0, y: 0, width: 200, height: 150), angle: 40)
        }
        let made = (icons + [photo]).map(recognize)
        check("значок или картинка не превращается в буквы", made.allSatisfy { $0 == .nothing }, "\(made.map { $0.map { "\($0)" } ?? "ошибка" })")
    }

    // MARK: Коды

    static func codes() {
        let link = "https://example.com/путь?a=1"
        let qr = code("CIQRCodeGenerator", link), other = code("CIQRCodeGenerator", "второй код"), bar = code("CICode128BarcodeGenerator", "SNIMOK-2026")
        func on(_ width: CGFloat, _ height: CGFloat, _ items: [(CGImage, CGRect)], text: Bool = false) -> CGImage {
            page(CGSize(width: width, height: height)) { ink in
                if text { for i in 0..<16 { write("Страница с текстом и маленьким кодом, строка \(i)", 10, 8 + CGFloat(i) * 22, color: ink) } }
                for (image, rect) in items { draw(image, rect) }
            }
        }
        func found(_ image: CGImage) -> [String] {
            if case .codes(let codes) = recognize(image) { codes.map(\.text) } else { [] }
        }
        let square = CGRect(x: 30, y: 30, width: 160, height: 160)
        check("QR-код", found(on(220, 220, [(qr, square)])) == [link])
        check("QR-код впритык", found(qr.cropping(to: CGRect(x: 5, y: 5, width: qr.width - 10, height: qr.height - 10))!) == [link])
        let inverted = CIImage(cgImage: qr).applyingFilter("CIColorInvert")
        check("QR-код белым по чёрному", found(CIContext().createCGImage(inverted, from: inverted.extent)!) == [link])
        check("два QR-кода слева направо", found(on(480, 220, [(other, square.offsetBy(dx: 250, dy: 0)), (qr, square)])) == [link, "второй код"])
        check("штрихкод", found(on(300, 110, [(bar, CGRect(x: 20, y: 20, width: 260, height: 70))])) == ["SNIMOK-2026"])
        let corner = recognize(on(700, 400, [(qr, CGRect(x: 590, y: 290, width: 100, height: 100))], text: true))
        var text = ""
        if case .text(let t) = corner { text = t }
        check("маленький код не мешает тексту страницы", text.contains("строка 0") && text.contains("строка 15"), String(text.prefix(60)))
    }

    static func code(_ filter: String, _ text: String) -> CGImage {
        let f = CIFilter(name: filter)!
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        let big = f.outputImage!.transformed(by: CGAffineTransform(scaleX: 5, y: 5))
        return CIContext().createCGImage(big, from: big.extent)!
    }

    // MARK: Картинки

    /// Светлая или тёмная страница, рисовать на ней нужно переданным цветом.
    static func page(_ size: CGSize, dark: Bool = false, _ body: (NSColor) -> Void) -> CGImage {
        picture(size, scale: 2) {
            if dark {
                NSColor(white: 0.12, alpha: 1).setFill()
                CGRect(origin: .zero, size: size).fill()
            }
            body(dark ? NSColor(white: 0.85, alpha: 1) : .black)
        }
    }

    static func draw(_ image: CGImage, _ rect: CGRect) {
        NSImage(cgImage: image, size: rect.size).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
