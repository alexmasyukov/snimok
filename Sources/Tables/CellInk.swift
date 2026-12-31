import CoreGraphics

/// Содержимое ячейки чёрным по белому, обрезанное впритык и без рамки таблицы.
struct CellInk {
    let image: CGImage
    /// Сплошная черта: так в таблицах отмечают «нет значения».
    let isDash: Bool

    init?(_ cell: CGImage) {
        let w = cell.width, h = cell.height
        guard let ctx = CGContext.gray(w, h) else { return nil }
        ctx.draw(cell, in: cell.bounds)
        guard let px = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var count = [Int](repeating: 0, count: 256)
        for i in 0..<w * h { count[Int(px[i])] += 1 }
        let paper = count.indices.max { count[$0] < count[$1] } ?? 255 // самая частая яркость
        func isInk(_ x: Int, _ y: Int) -> Bool { abs(Int(px[y * w + x]) - paper) > 50 }
        // Линия во всю ширину или высоту — рамка таблицы.
        let columns = (0..<w).filter { x in (0..<h).count { isInk(x, $0) } * 10 < h * 9 }
        let rows = (0..<h).filter { y in (0..<w).count { isInk($0, y) } * 10 < w * 9 }
        let xs = columns.filter { x in rows.contains { isInk(x, $0) } }, ys = rows.filter { y in columns.contains { isInk($0, y) } }
        guard let x0 = xs.first, let x1 = xs.last, let y0 = ys.first, let y1 = ys.last else { return nil }
        let box = CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
        let filled = ys.reduce(0) { sum, y in sum + xs.count { isInk($0, y) } }
        isDash = box.width > box.height * 1.8 && Double(filled) > Double(box.width * box.height) * 0.8
        if paper < 128 { for i in 0..<w * h { px[i] = 255 - px[i] } }
        guard let image = ctx.makeImage()?.cropping(to: box) else { return nil }
        self.image = image
    }
}
