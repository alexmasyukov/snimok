import AppKit

/// Склейка прокрутки на нарисованных страницах.
extension SelfTest {
    static func stitching(_ out: URL) {
        let w: CGFloat = 500, view: CGFloat = 400, head: CGFloat = 40, foot: CGFloat = 30, side: CGFloat = 90
        let pageHeight: CGFloat = 2200
        func page(_ fixed: Bool, _ y: CGFloat, height: CGFloat) -> CGImage {
            picture(CGSize(width: w, height: height), scale: 2) {
                for i in 0..<73 {
                    write("\(i). Абзац номер \(i * 7919 % 1000), текст \(String(repeating: "слово ", count: i * 31 % 7 + 1))",
                          side + 10, head + 8 + CGFloat(i) * 29 - y)
                }
                guard fixed else { return }
                NSColor.darkGray.setFill()
                CGRect(x: 0, y: 0, width: w, height: head).fill()
                CGRect(x: 0, y: height - foot, width: w, height: foot).fill()
                write("Шапка сайта", 10, 10, color: .white)
                write("Подвал", 10, height - 22, color: .white)
                NSColor(white: 0.9, alpha: 1).setFill()
                CGRect(x: 0, y: head, width: side, height: height - head - foot).fill()
                for i in 0..<6 where view - foot > head + 20 + CGFloat(i) * 40 { write("Меню \(i)", 10, head + 12 + CGFloat(i) * 40) }
            }
        }
        // Рывки, паузы и движение назад, как у живой прокрутки.
        let positions: [CGFloat] = [0, 0, 3, 40, 41.5, 160, 300, 300, 260, 60, 200, 420, 640, 700, 860, 1000, 1210, 1400, 1500, 1700, 1800]
        for fixed in [false, true] {
            let s = Stitcher()
            var lost = 0
            let started = Date()
            for y in positions where s.add(page(fixed, y, height: view)) == .lost { lost += 1 }
            let took = Date().timeIntervalSince(started) / Double(positions.count)
            let result = s.result()!
            let expected = page(fixed, 0, height: pageHeight)
            let name = fixed ? "с шапкой, подвалом и меню" : "простая страница"
            check("склейка: \(name), высота", result.height == expected.height && lost == 0,
                  "\(result.height)/\(expected.height), потеряно \(lost), \(Int(took * 1000)) мс на кадр")
            if result.height == expected.height {
                // Меню закреплено, поэтому сравнивается только прокручиваемая часть.
                let area = CGRect(x: side * 2, y: 0, width: (w - side) * 2, height: pageHeight * 2)
                let off = result.cropping(to: area)!.difference(from: expected.cropping(to: area)!)
                check("склейка: \(name), содержимое", off < 0.0005, String(format: "отличается %.5f", off))
            }
            result.write(to: out.appendingPathComponent(fixed ? "scroll-fixed.png" : "scroll-plain.png"))
        }
        let s = Stitcher()
        _ = s.add(page(false, 0, height: view))
        check("склейка: слишком большой рывок замечен", s.add(page(false, 1500, height: view)) == .lost)
        check("склейка: после возврата продолжает", s.add(page(false, 200, height: view)) == .moved)
    }
}
