import AppKit

/// Чтение одной-двух букв или цифр.
///
/// Сама по себе такая картинка для Vision — пятно: цифру он теряет или путает 6 и 9, не зная, где верх.
/// Поэтому она ставится в строку вплотную за словом «Номер», а из ответа берётся то, что после него.
/// На 192 пробах так верны все ответы, а без слова — 130.
enum ShortText {
    private static let label = "Номер"
    private static let cap: CGFloat = 28 // высота цифры в пикселях
    private static let height: CGFloat = 76

    /// Пусто — не прочлось, ничего не нарисовано или там значок: в настоящих буквах и цифрах
    /// движок уверен полностью, в значках обычно наполовину.
    static func read(_ image: CGImage) throws -> String {
        guard let ink = Ink(image)?.cropped(), let line = line(ink) else { return "" }
        guard let found = try OCR.pass(line).first(where: { $0.text.hasPrefix(label) && $0.confidence > 0.9 }) else { return "" }
        let text = found.text.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }
        // Знак перед числом движок отрывает: «- 5» — это «-5».
        return text.replacing(/^([-–−+]) (?=\d)/) { String($0.1) }
    }

    /// Строка «Номер …» с картинкой на конце.
    private static func line(_ image: CGImage) -> CGImage? {
        let font = NSFont.systemFont(ofSize: cap / 0.705) // доля высоты цифры в кегле San Francisco
        let text = [NSAttributedString.Key.font: font, .foregroundColor: NSColor.black]
        let start = cap + (label + " " as NSString).size(withAttributes: text).width
        let size = CGSize(width: CGFloat(image.width) * cap / CGFloat(image.height), height: cap)
        guard let ctx = CGContext.bitmap(Int(start + size.width + cap), Int(height)) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.interpolationQuality = .high
        let base = (height - cap) / 2
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        (label as NSString).draw(at: CGPoint(x: cap, y: base + font.descender), withAttributes: text)
        NSGraphicsContext.restoreGraphicsState()
        ctx.draw(image, in: CGRect(origin: CGPoint(x: start, y: base), size: size))
        return ctx.makeImage()
    }
}
