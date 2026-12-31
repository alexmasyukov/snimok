import AppKit
import CoreImage

/// Короткий текст, коды и таблицы: всё, что ⌘⇧8 различает сам.
extension SelfTest {
    private static func recognize(_ image: CGImage) -> Recognition? { wait { try? await Recognizer.recognize(image) } }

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

    // MARK: Таблицы

    enum Look: String, CaseIterable { case framed = "с рамками", ruled = "с линиями", plain = "без линий" }

    static func tables() {
        let table = Table([["", "", ""], ["a & b", "", "- 1"], ["<c>", "", "О"], ["О", "", "5"]])
        check("таблица: лишнее убрано, числа исправлены, HTML не ломается", table.tsv == "a & b\t-1\n<c>\t0\nО\t5"
                && table.html == "<table border=\"1\"><tr><td>a &amp; b</td><td>-1</td></tr><tr><td>&lt;c&gt;</td><td>0</td></tr><tr><td>О</td><td>5</td></tr></table>")
        guard #available(macOS 26.0, *) else { return print("      таблицы: нужна macOS 26") }
        let goods = [["Товар", "Цена", "Штук", "Сумма"], ["Хлеб ржаной", "52,50", "2", "105,00"], ["Молоко", "90", "", "90,00"],
                     ["Coffee beans", "1 290", "1", "1 290,00"], ["Итого", "", "4", "1 485,00"]]
        for look in Look.allCases { for dark in [false, true] {
            compare("таблица \(look.rawValue)\(dark ? ", тёмная" : "")", goods, picture(of: goods, look, dark: dark, columns: [132, 132, 132, 132]))
        } }
        // Много одиночных цифр: именно их движок теряет чаще всего.
        let marks = [["Ученик", "Пн", "Вт", "Ср", "Чт", "Пт"]] + (0..<14).map { i in
            ["Ученик \(10 + i)"] + (0..<5).map { "\((i * 3 + $0 * 7) % 10)" }
        }
        compare("таблица с 70 одиночными цифрами", marks, picture(of: marks, .framed, columns: [120, 60, 60, 60, 60, 60]))
        let keys = [["Клавиши", "Действие"], ["Delete", "Удалить выбранную фигуру и больше ничего не трогать"], ["Enter", "Скопировать картинку с пометками и закрыть редактор"],
                    ["Escape", "Закрыть редактор и ничего никуда не сохранять"]]
        compare("таблица с длинным описанием", keys, picture(of: keys, .framed, columns: [110, 400]))

        let inner = picture(of: goods, .framed, columns: [132, 132, 132, 132])
        let whole = recognize(page(CGSize(width: 560, height: 280)) { ink in
            write("Счёт за декабрь", 20, 8, size: 15, color: ink)
            draw(inner, CGRect(x: 0, y: 40, width: CGFloat(inner.width) / 2, height: CGFloat(inner.height) / 2))
            write("Оплатить до 15 января", 20, 250, color: ink)
        })
        var lines: [Substring] = []
        if case .table(let plain, let html) = whole, html.contains("<p>Счёт за декабрь</p><table") { lines = plain.split(separator: "\n") }
        check("текст вокруг таблицы не теряется", lines.count == 7 && lines.first == "Счёт за декабрь" && lines.last == "Оплатить до 15 января", "\(lines)")

        let article = page(CGSize(width: 700, height: 220)) { ink in
            for i in 0..<9 {
                write("Левая колонка статьи, строка \(i) идёт", 10, 8 + CGFloat(i) * 22, color: ink)
                write("Правая колонка про другое, фраза \(i * 7)", 360, 8 + CGFloat(i) * 22, color: ink)
            }
        }
        let menu = page(CGSize(width: 700, height: 220)) { ink in
            for (i, word) in ["Главная", "Новости", "О нас", "Контакты", "Помощь"].enumerated() { write(word, 10, 10 + CGFloat(i) * 40, color: ink) }
            for i in 0..<9 { write("Текст страницы рядом с меню, предложение номер \(i) здесь.", 200, 8 + CGFloat(i) * 22, color: ink) }
        }
        let paragraph = page(CGSize(width: 560, height: 190)) { ink in
            for i in 0..<8 { write("Обычный абзац текста, строка \(i), в котором нет никакой таблицы.", 10, 8 + CGFloat(i) * 22, color: ink) }
        }
        for (name, image) in [("статья в две колонки", article), ("меню рядом с текстом", menu), ("абзац", paragraph)] {
            var isText = false
            if case .text = recognize(image) { isText = true }
            check("\(name) — не таблица", isText)
        }
    }

    /// Пробелы внутри чисел не сравниваются: движок ставит их по-разному.
    private static func compare(_ name: String, _ expected: [[String]], _ image: CGImage) {
        let started = Date(), found = recognize(image)
        let took = Int(Date().timeIntervalSince(started) * 1000)
        guard case .table(let plain, _) = found else { return check(name, false, found.map { "\($0)" } ?? "ошибка") }
        let got = plain.components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }
        func bare(_ s: String) -> String { s.filter { $0 != " " } }
        guard got.count == expected.count, got.allSatisfy({ $0.count == expected[0].count }) else { return check(name, false, "\(got)") }
        let wrong = zip(expected.joined(), got.joined()).filter { bare($0) != bare($1) }.map { "\($0) → \($1)" }
        check(name, wrong.isEmpty, "\(took) мс \(wrong.isEmpty ? "" : "\(wrong)")")
    }

    static func picture(of rows: [[String]], _ look: Look, dark: Bool = false, columns: [CGFloat]) -> CGImage {
        let line: CGFloat = 34, width = columns.reduce(0, +)
        return page(CGSize(width: width + 30, height: line * CGFloat(rows.count) + 20), dark: dark) { ink in
            for (y, row) in rows.enumerated() {
                var x: CGFloat = 15
                for (c, text) in row.enumerated() {
                    let cell = CGRect(x: x, y: 10 + CGFloat(y) * line, width: columns[c], height: line)
                    NSColor(white: dark ? 0.35 : 0.78, alpha: 1).set()
                    if look == .framed { NSBezierPath.stroke(cell) }
                    if look == .ruled { CGRect(x: cell.minX, y: cell.maxY - 1, width: cell.width, height: 1).fill() }
                    write(text, cell.minX + 8, cell.minY + 9, color: ink)
                    x += columns[c]
                }
            }
        }
    }

    // MARK: Картинки

    /// Светлая или тёмная страница, рисовать на ней нужно переданным цветом.
    private static func page(_ size: CGSize, dark: Bool = false, _ body: (NSColor) -> Void) -> CGImage {
        picture(size, scale: 2) {
            if dark {
                NSColor(white: 0.12, alpha: 1).setFill()
                CGRect(origin: .zero, size: size).fill()
            }
            body(dark ? NSColor(white: 0.85, alpha: 1) : .black)
        }
    }

    private static func draw(_ image: CGImage, _ rect: CGRect) {
        NSImage(cgImage: image, size: rect.size).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
