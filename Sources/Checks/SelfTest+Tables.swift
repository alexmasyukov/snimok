import AppKit

/// Таблицы: своя клавиша, свой код и своя часть проверки.
extension SelfTest {
    enum Look: String, CaseIterable { case framed = "с рамками", ruled = "с линиями", plain = "без линий" }

    static func tables() {
        let table = Table([["", "", ""], ["a & b", "", "- 1"], ["<c>", "", "О"], ["О", "", "5"]])
        check("таблица: лишнее убрано, числа исправлены, HTML не ломается", table.tsv == "a & b\t-1\n<c>\t0\nО\t5"
                && Table.html([table]) == "<meta charset=\"utf-8\"><table border=\"1\"><tr><td>a &amp; b</td><td>-1</td></tr>"
                + "<tr><td>&lt;c&gt;</td><td>0</td></tr><tr><td>О</td><td>5</td></tr></table>")
        guard #available(macOS 26.0, *) else { return print("      таблицы: нужна macOS 26") }
        let started = Date()
        wait { await TableReader.warmUp() } as Void
        print("      прогрев: \(String(format: "%.1f", Date().timeIntervalSince(started))) с")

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
        let temperature = [["Город", "Ночь", "День"], ["Москва", "-7", "—"], ["Сочи", "9", "14"]]
        compare("минусы и прочерки", temperature, picture(of: temperature, .framed, columns: [120, 90, 90]))

        compare("суммы без чужих букв", sums, picture(of: sums, .ruled, columns: [110, 110, 110, 110, 110]))

        let inner = picture(of: goods, .framed, columns: [132, 132, 132, 132])
        compare("текст вокруг в таблицу не попадает", goods, page(CGSize(width: 560, height: 280)) { ink in
            write("Счёт за декабрь", 20, 8, size: 15, color: ink)
            draw(inner, CGRect(x: 0, y: 40, width: CGFloat(inner.width) / 2, height: CGFloat(inner.height) / 2))
            write("Оплатить до 15 января", 20, 250, color: ink)
        })
        let paragraph = page(CGSize(width: 560, height: 190)) { ink in
            let lines = ["Запись начинается только по кнопке, Enter или повторному", "хоткею: до этого можно подготовить экран. Во время неё рядом",
                         "с областью видны время и кнопка «Стоп», в видео они не", "попадают, как и остальные окна. Файлы сохраняются в папку,",
                         "после записи она открывается сама. Микрофон не пишется."]
            for (i, line) in lines.enumerated() { write(line, 10, 8 + CGFloat(i) * 22, color: ink) }
        }
        check("в абзаце таблицы нет", find(paragraph)?.isEmpty == true)
        check("на пустом месте таблицы нет", find(page(CGSize(width: 200, height: 100)) { _ in })?.isEmpty == true)
    }

    /// На длинных числах движок чаще всего подставляет чужие буквы.
    static let sums = (0..<14).map { row in (0..<5).map { "\(50000 + (row * 7919 + $0 * 12347) % 49999),\(10 + (row * 37 + $0 * 53) % 90)" } }

    @available(macOS 26.0, *)
    private static func find(_ image: CGImage) -> [Table]? { wait { try? await TableReader.find(in: image) } }

    /// Пробелы внутри чисел не сравниваются: движок ставит их по-разному.
    @available(macOS 26.0, *)
    private static func compare(_ name: String, _ expected: [[String]], _ image: CGImage) {
        let started = Date(), found = find(image)
        let took = Int(Date().timeIntervalSince(started) * 1000)
        guard let found, found.count == 1 else { return check(name, false, "таблиц: \(found.map { "\($0.count)" } ?? "ошибка")") }
        let got = found[0].rows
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
}
