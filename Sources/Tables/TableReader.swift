import AppKit
import Vision

/// Находит таблицы в выделенной области, сверху вниз.
///
/// Каждая ячейка читается дважды: движком таблиц и движком строк. Оба иногда портят длинные числа,
/// «50449,80» → «50449,8îŚš», или молча теряют цифру, но редко одинаково. Где ответы разошлись, ячейка
/// вырезается и читается отдельно: так движок не ошибается.
@available(macOS 26.0, *)
enum TableReader {
    static func find(in image: CGImage) async throws -> [Table] {
        guard let picture = TablePicture(image) else { return [] }
        let sources = try await TableEngine.tables(in: picture.image)
        let lines = sources.isEmpty ? [] : try TableEngine.lines(in: picture.image)
        var found: [(table: Table, top: CGFloat)] = []
        for source in sources {
            let table = try read(source, picture, lines)
            if table.rows.count * table.width > 1 { found.append((table, source.boundingRegion.boundingBox.cgRect.maxY)) }
        }
        return found.sorted { $0.top > $1.top }.map(\.table)
    }

    private struct Cell {
        let row: Int, column: Int, box: CGRect
        var text: String
        /// Место, которое надо перечитать: два чтения не совпали.
        let doubt: CGRect?
        var isShort: Bool { text.count < 4 }
    }

    private static func read(_ source: DocumentObservation.Container.Table, _ picture: TablePicture, _ lines: [TableEngine.Line]) throws -> Table {
        var cells = cells(of: source, lines)
        try rereadDoubtful(&cells, picture)
        try readShort(&cells, picture)
        let height = (cells.map(\.row).max() ?? -1) + 1, width = (cells.map(\.column).max() ?? -1) + 1
        var grid = [[String]](repeating: [String](repeating: "", count: width), count: height)
        for cell in cells { grid[cell.row][cell.column] = cell.text }
        return Table(grid)
    }

    /// Все ячейки и первый вариант их текста. Объединённая остаётся в своём верхнем левом углу.
    private static func cells(of source: DocumentObservation.Container.Table, _ lines: [TableEngine.Line]) -> [Cell] {
        var seen = Set<[Int]>()
        return source.rows.flatMap { $0 }.compactMap { cell in
            let row = cell.rowRange.lowerBound, column = cell.columnRange.lowerBound
            guard seen.insert([row, column]).inserted else { return nil }
            let box = cell.content.boundingRegion.boundingBox.cgRect
            let (text, doubt) = compare(joined(cell.content.text.transcript), Self.lines(in: box, lines), cell: box)
            return Cell(row: row, column: column, box: box, text: text, doubt: doubt)
        }
    }

    private static func rereadDoubtful(_ cells: inout [Cell], _ picture: TablePicture) throws {
        for i in cells.indices.filter({ cells[$0].doubt != nil && !cells[$0].isShort }).prefix(100) {
            if let doubt = cells[i].doubt, let text = try reread(doubt, picture) { cells[i].text = text }
        }
    }

    /// Одиночные цифры теряются чаще всего, а пропажу в таблице не заметишь: короткое читается по-своему.
    private static func readShort(_ cells: inout [Cell], _ picture: TablePicture) throws {
        let short = cells.indices.filter { cells[$0].text.count < 2 || (cells[$0].doubt != nil && cells[$0].isShort) }
            .compactMap { i in picture.crop(cells[i].box).map { (index: i, image: $0) } }
        for (cell, text) in zip(short, try CellReader.read(short.map(\.image))) where !text.isEmpty { cells[cell.index].text = text }
    }

    /// Строки, целиком лежащие в ячейке, в порядке чтения. Если хоть одна вылезла в соседнюю, не годится ни одна.
    private static func lines(in cell: CGRect, _ lines: [TableEngine.Line]) -> [TableEngine.Line] {
        let inside = lines.filter { cell.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        let slack = (inside.map(\.box.height).min() ?? 0) / 2
        guard inside.allSatisfy({ $0.box.minX > cell.minX - slack && $0.box.maxX < cell.maxX + slack }) else { return [] }
        return inside.sorted { a, b in
            abs(a.box.midY - b.box.midY) > min(a.box.height, b.box.height) / 2 ? a.box.midY > b.box.midY : a.box.minX < b.box.minX
        }
    }

    private static func compare(_ first: String, _ lines: [TableEngine.Line], cell: CGRect) -> (text: String, doubt: CGRect?) {
        let second = joined(lines.map(\.text).joined(separator: " "))
        let text = second.isEmpty || (isForeign(second) && !first.isEmpty && !isForeign(first)) ? first : second
        let agree = !isForeign(text) && (second.isEmpty || first.filter { $0 != " " } == second.filter { $0 != " " })
        // Ячейку в несколько строк одной полосой не перечитать.
        guard !agree, lines.count < 2, max(first.count, second.count) > 1 else { return (text, nil) }
        return (text, lines.first?.box ?? cell)
    }

    private static func reread(_ box: CGRect, _ picture: TablePicture) throws -> String? {
        let margin = box.height / 4, shape = CGFloat(picture.image.height) / CGFloat(picture.image.width)
        guard let crop = picture.crop(box.insetBy(dx: -margin * shape, dy: -margin)) else { return nil }
        for scale in [3, 2] as [CGFloat] {
            guard let line = TablePicture(crop, scale: scale) else { continue }
            // Сверху и снизу могли попасть края соседних строк.
            let text = try TableEngine.lines(in: line.image).filter { (0.3...0.7).contains($0.box.midY) }
                .sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
            if !text.isEmpty, !isForeign(text) { return joined(text) }
        }
        return nil
    }

    /// Буквы вроде «ą», «ł», «ș»: ни в русском, ни в английском их нет. «é» и «ü» сюда не входят.
    private static func isForeign(_ text: String) -> Bool { text.unicodeScalars.contains { (0x100...0x24F).contains($0.value) } }

    private static func joined(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// Готовит модели на маленькой таблице с одиночными цифрами: и строение, и чтение ячеек.
    static func warmUp() async {
        guard let sample = sample() else { return }
        let started = Date()
        do {
            _ = try await find(in: sample)
            _ = try CellReader.read([sample])
            TableEngine.log.notice("tables ready in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        } catch {
            TableEngine.log.error("tables warm-up failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func sample() -> CGImage? {
        guard let ctx = CGContext.bitmap(500, 160) else { return nil }
        ctx.fill()
        ctx.withAppKit {
            for (i, word) in ["Проверка", "Test 123", "Строка", "Line 45"].enumerated() {
                (word as NSString).draw(at: CGPoint(x: 30 + i % 2 * 240, y: 92 - i / 2 * 60), withAttributes: [.font: NSFont.systemFont(ofSize: 30)])
            }
        }
        return ctx.makeImage()
    }
}
