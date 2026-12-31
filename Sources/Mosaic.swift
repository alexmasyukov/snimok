import CoreGraphics
import Foundation

/// Замыленная копия снимка: один пиксель на блок. Считается один раз на размер блока,
/// дальше замыливание любой области — просто окошко в эту копию.
final class Mosaic {
    struct Tile {
        let image: CGImage
        let size: CGSize // в точках; чуть больше снимка, потому что крайние блоки целые
    }

    private let image: CGImage
    private let scale: CGFloat
    private var cache: [Int: Tile] = [:]

    init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
    }

    func tile(block points: CGFloat) -> Tile? {
        let block = max(1, Int((points * scale).rounded()))
        if let ready = cache[block] { return ready }
        guard let tiny = shrink(by: block) else { return nil }
        let side = CGFloat(block) / scale
        let tile = Tile(image: tiny, size: CGSize(width: CGFloat(tiny.width) * side, height: CGFloat(tiny.height) * side))
        cache[block] = tile
        return tile
    }

    /// Честное среднее по каждому блоку: ни один исходный пиксель не проходит насквозь.
    private func shrink(by block: Int) -> CGImage? {
        let w = image.width, h = image.height
        let cols = (w + block - 1) / block, rows = (h + block - 1) / block
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        var out = [UInt8](repeating: 255, count: cols * rows * 4)
        let perBand = max(1, 256 / block)
        out.withUnsafeMutableBytes { raw in
            nonisolated(unsafe) let target = raw.bindMemory(to: UInt8.self).baseAddress!
            DispatchQueue.concurrentPerform(iterations: (rows + perBand - 1) / perBand) { band in
                let firstRow = band * perBand, lastRow = min(rows, firstRow + perBand)
                let y0 = firstRow * block, y1 = min(h, lastRow * block)
                guard let part = image.cropping(to: CGRect(x: 0, y: y0, width: w, height: y1 - y0)),
                      let ctx = CGContext(data: nil, width: w, height: y1 - y0, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: info), let data = ctx.data else { return }
                ctx.draw(part, in: CGRect(x: 0, y: 0, width: w, height: y1 - y0))
                let src = data.assumingMemoryBound(to: UInt8.self), stride = ctx.bytesPerRow
                for row in firstRow..<lastRow {
                    let top = row * block - y0, bottom = min(top + block, y1 - y0)
                    for col in 0..<cols {
                        let left = col * block, right = min(left + block, w)
                        var r = 0, g = 0, b = 0
                        for y in top..<bottom {
                            var p = y * stride + left * 4
                            for _ in left..<right {
                                r += Int(src[p]); g += Int(src[p + 1]); b += Int(src[p + 2])
                                p += 4
                            }
                        }
                        let n = (bottom - top) * (right - left), i = (row * cols + col) * 4
                        target[i] = UInt8(r / n); target[i + 1] = UInt8(g / n); target[i + 2] = UInt8(b / n)
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: cols, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cols * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }
}
