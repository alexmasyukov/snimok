import AppKit

/// Готовая картинка из холста.
extension Canvas {
    /// Выбранная область с пометками, в пикселях оригинала.
    func render() -> CGImage? {
        finishText()
        guard let mosaic, let selection, let crop = croppedBase(),
              let ctx = CGContext.bitmap(crop.width, crop.height, crop.drawableSpace) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        let corner = pixelRect(selection).origin
        ctx.drawFlipped(scale: imageScale) {
            ctx.translateBy(x: -corner.x / imageScale, y: -corner.y / imageScale)
            annotations.forEach { $0.draw(in: ctx, mosaic: mosaic) }
        }
        return ctx.makeImage()
    }

    /// Выбранная область без пометок.
    func croppedBase() -> CGImage? {
        selection.flatMap { image?.cropping(to: pixelRect($0)) }
    }

    private func pixelRect(_ r: CGRect) -> CGRect {
        let s = imageScale
        let x = (r.minX * s).rounded(), y = (r.minY * s).rounded()
        return CGRect(x: x, y: y, width: max(1, (r.maxX * s).rounded() - x), height: max(1, (r.maxY * s).rounded() - y))
            .intersection(CGRect(x: 0, y: 0, width: (bounds.width * s).rounded(), height: (bounds.height * s).rounded()))
    }
}
