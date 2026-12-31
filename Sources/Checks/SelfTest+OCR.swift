import AppKit

/// Распознавание и его устойчивость к сбоям.
extension SelfTest {
    static func engineFailures() {
        struct Broken: Error {}
        var tries: [Bool] = []
        func failing(times: Int) -> String? {
            tries = []
            return try? TextEngine.retrying(pause: times < 2 ? 5 : 0) { onCPU in
                tries.append(onCPU)
                if tries.count <= times { throw Broken() }
                return "готово"
            }
        }
        let failed = Date()
        check("OCR: после сбоя движка сразу идёт на процессор", failing(times: 1) == "готово" && tries == [false, true]
                && Date().timeIntervalSince(failed) < 1)
        check("OCR: два сбоя подряд не мешают", failing(times: 2) == "готово" && tries == [false, true, false])
        check("OCR: постоянная ошибка не прячется", (try? TextEngine.retrying(pause: 0) { _ -> String in throw Broken() }) == nil)
    }

    static func plainText() {
        let started = Date()
        Recognizer.warmUp()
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

    /// На длинных числах движок чаще всего подставляет чужие буквы.
    static func foreignLetters() {
        let image = picture(of: sums, .ruled, columns: [110, 110, 110, 110, 110])
        let raw = Prepared(image, scale: Prepared.scale(for: image)).flatMap { try? TextEngine.lines(in: $0.image) } ?? []
        let started = Date(), numbers = ((try? OCR.recognize(image)) ?? []).map(\.text), expected = Set(sums.joined())
        let took = Int(Date().timeIntervalSince(started) * 1000)
        let spoiled = raw.indices.filter { OCR.hasForeignLetters(raw[$0].text) }
        // Изредка движок молча теряет цифру. По буквам этого не увидеть, поэтому такие числа только печатаются.
        check("чужие буквы в суммах исправлены", numbers.count == raw.count && !spoiled.isEmpty && spoiled.allSatisfy { expected.contains(numbers[$0]) },
              "\(took) мс, движок испортил \(spoiled.count) из \(raw.count), осталось неверных: \(numbers.filter { !expected.contains($0) })")
    }
}
