import CoreGraphics

/// Найденный кусок текста и его место: пиксели картинки, ноль слева сверху.
struct TextPiece {
    let text: String
    let box: CGRect
}

/// Распознавание текста через Apple Vision. Всё происходит на этом Mac, без сети.
///
/// Vision теряет мелкий текст, выделенный впритык, поэтому картинка сначала
/// увеличивается и получает поля цвета фона. Если первый проход ничего не нашёл,
/// пробуются другие масштабы.
enum OCR {
    static func recognize(_ image: CGImage) throws -> [TextPiece] {
        var lastError: Error?
        var succeeded = false
        let usual = Prepared.scale(for: image)
        for scale in [usual] + [2, 4, 1].filter({ $0 != usual }) {
            guard let prepared = Prepared(image, scale: scale) else { continue }
            do {
                let found = try TextEngine.lines(in: prepared.image)
                succeeded = true
                if !found.isEmpty { return repaired(found.map { TextPiece(text: $0.text, box: prepared.original($0.box)) }, in: image) }
            } catch {
                lastError = error
            }
        }
        // Ошибку движка нельзя выдавать за «текста нет».
        if !succeeded, let lastError { throw lastError }
        return []
    }

    // MARK: Чужие буквы

    /// Движок знает десятки языков и в длинных числах принимает последние цифры за чужие буквы:
    /// «86350,94» → «86350,9ął», причём с полной уверенностью. В плотной таблице так портится каждое пятое.
    /// Та же строка, вырезанная отдельно, читается верно.
    private static func repaired(_ pieces: [TextPiece], in image: CGImage) -> [TextPiece] {
        var pieces = pieces
        // Предел нужен для настоящего польского или чешского текста: там такие все строки.
        for i in pieces.indices.filter({ hasForeignLetters(pieces[$0].text) }).prefix(60) {
            guard let text = reread(pieces[i].box, in: image) else { continue }
            pieces[i] = TextPiece(text: text, box: pieces[i].box)
        }
        return pieces
    }

    private static func reread(_ box: CGRect, in image: CGImage) -> String? {
        let margin = box.height / 4
        guard let line = image.cropping(to: box.insetBy(dx: -margin, dy: -margin).integral.intersection(image.bounds)) else { return nil }
        for scale in [3, 2] as [CGFloat] {
            guard let prepared = Prepared(line, scale: scale), let found = try? TextEngine.lines(in: prepared.image) else { continue }
            // Сверху и снизу могли попасть края соседних строк.
            let text = found.filter { (0.3...0.7).contains($0.box.midY) }.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
            if !text.isEmpty, !hasForeignLetters(text) { return text }
        }
        return nil
    }

    /// Буквы вроде «ą», «ł», «ș»: ни в русском, ни в английском их нет. «é» и «ü» сюда не входят.
    static func hasForeignLetters(_ text: String) -> Bool { text.unicodeScalars.contains { (0x100...0x24F).contains($0.value) } }

    // MARK: Строки

    /// Собирает куски в текст: сверху вниз, слева направо.
    static func text(_ pieces: [TextPiece]) -> String {
        rows(pieces).map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }

    private static func rows(_ pieces: [TextPiece]) -> [[TextPiece]] {
        var rows: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let anchor = rows.last?.first, abs(anchor.box.midY - piece.box.midY) < min(anchor.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}
