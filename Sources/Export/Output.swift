import AppKit

/// Готовая картинка: размер, кодирование, буфер обмена и файлы.
@MainActor
enum Output {
    /// У проверок свой буфер, чтобы не портить пользователю содержимое общего.
    static let board: NSPasteboard = Launch.mode == .app ? .general : .withUniqueName()

    /// Сколько пикселей готовой картинки приходится на точку экрана.
    static func scale(for screen: CGFloat) -> CGFloat { Settings.shared.downscaleRetina ? min(1, screen) : screen }

    /// При `target` меньше исходного убирает удвоение Retina.
    nonisolated static func resize(_ image: CGImage, from scale: CGFloat, to target: CGFloat) -> CGImage {
        guard target < scale else { return image }
        func side(_ v: Int) -> Int { max(1, Int((CGFloat(v) * target / scale).rounded())) }
        guard let ctx = CGContext.bitmap(side(image.width), side(image.height), image.drawableSpace) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        return ctx.makeImage() ?? image
    }

    nonisolated static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }

    static func copy(png data: Data) {
        board.clearContents()
        board.setData(data, forType: .png)
    }

    /// `html` нужен таблице: Word и «Заметки» вставят её таблицей, а Excel и Numbers разложат `text` по ячейкам.
    static func copy(_ text: String, html: String? = nil) {
        board.clearContents()
        board.setString(text, forType: .string)
        if let html { board.setString(html, forType: .html) }
    }

    nonisolated static func save(png data: Data, to folder: URL) throws -> URL {
        let url = try newFile("Снимок", "png", in: folder)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// Свободное имя с датой. Папка создаётся, если её нет.
    nonisolated static func newFile(_ name: String, _ ext: String, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = name + " " + format.string(from: Date())
        var url = folder.appendingPathComponent(base + "." + ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }
}
