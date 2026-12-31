import AppKit

/// Распознавание и его устойчивость к сбоям.
extension SelfTest {
    static func recognition() {
        struct Broken: Error {}
        var tries: [Int] = []
        let value = try? OCR.retrying(pause: 0) { n -> String in
            tries.append(n)
            if n < 2 { throw Broken() }
            return "готово"
        }
        check("OCR: два сбоя подряд не мешают", value == "готово" && tries == [0, 1, 2])
        check("OCR: постоянная ошибка не прячется", (try? OCR.retrying(pause: 0) { _ -> String in throw Broken() }) == nil)
        let started = Date()
        wait { await Recognizer.warmUp() } as Void
        print("      прогрев: \(String(format: "%.1f", Date().timeIntervalSince(started))) с")
        for (text, size) in [("Ок", 11), ("Нет", 11), ("Save", 11), ("npm run build", 11), ("Ошибка 404: страница не найдена", 13)] as [(String, CGFloat)] {
            for dark in [false, true] {
                let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
                let image = picture(CGSize(width: ceil(width) + 6, height: size + 8), scale: 1) {
                    if dark {
                        NSColor(white: 0.12, alpha: 1).setFill()
                        CGRect(x: 0, y: 0, width: 1000, height: 100).fill()
                    }
                    write(text, 3, 2, size: size, color: dark ? NSColor(white: 0.75, alpha: 1) : .black)
                }
                let got: String
                do { got = OCR.text(try OCR.recognize(image)) } catch { got = "ошибка: \(error)" }
                check("OCR \(dark ? "тёмный" : "светлый") «\(text)»", got == text, got == text ? "" : "получено «\(got)»")
            }
        }
        let blank = picture(CGSize(width: 200, height: 100), scale: 1) {}
        check("OCR: на пустом месте пусто", (try? OCR.recognize(blank))?.isEmpty == true)
    }
}
