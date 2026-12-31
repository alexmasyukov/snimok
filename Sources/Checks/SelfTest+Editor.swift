import AppKit
import Carbon.HIToolbox

/// Редактор: выделение, рисование, клавиатура, сохранение.
extension SelfTest {
    static func editor(_ out: URL) {
        let desk = Desk(out: out)
        selecting(desk)
        drawing(desk)
        commands(desk)
        let final = desk.canvas.render()!
        final.write(to: out.appendingPathComponent("editor-result.png"))
        panels(desk, final)
        saving(final, out)
    }

    // MARK: Область и рисование

    private static func selecting(_ desk: Desk) {
        let canvas = desk.canvas, hand = desk.hand
        canvas.setTool(.ellipse)
        check("новый снимок всегда начинается со стрелки", Canvas(image: desk.image, size: Desk.size, scale: 2, mode: .edit).tool == .arrow)
        canvas.setTool(.move)

        hand.click((100, 100))
        check("клик сам ничего не выделяет", canvas.selection == nil)
        canvas.clearSelection()
        func expect(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            check(name, canvas.selection == CGRect(x: x, y: y, width: w, height: h), "\(canvas.selection ?? .null)")
        }
        hand.drag([(800, 500), (400, 300), (50, 40)])
        expect("выделение справа налево", 50, 40, 750, 460)
        hand.drag([(800, 500), (900, 560)])
        expect("растягивание за угол", 50, 40, 850, 520)
        hand.drag([(300, 300), (310, 305)])
        expect("перемещение области", 60, 45, 850, 520)
        // За плашку и рамку область таскается даже с включённой стрелкой.
        hand.key(Int(Tool.arrow.keyCode))
        let grip = canvas.labelFrame!.integral.insetBy(dx: 5, dy: 5)
        hand.drag([(grip.minX, grip.minY), (grip.minX + 30, grip.minY + 20)])
        expect("перетаскивание за плашку размера", 90, 65, 850, 520)
        hand.drag([(300, 65), (270, 45)])
        expect("перетаскивание за рамку", 60, 45, 850, 520)
        check("перетаскивание ничего не нарисовало", canvas.annotations.isEmpty)
        hand.key(Int(Tool.move.keyCode))
        let clean = canvas.render()!
        check("размер в пикселях", clean.width == 1700 && clean.height == 1040)
        check("без пометок совпадает с оригиналом",
              clean.rgba == desk.image.cropping(to: CGRect(x: 120, y: 90, width: 1700, height: 1040))!.rgba)
    }

    private static func drawing(_ desk: Desk) {
        let canvas = desk.canvas, hand = desk.hand
        for (tool, color, points) in [
            (Tool.arrow, 0, [(150, 480), (330, 380)]), (.line, 1, [(400, 480), (560, 380)]),
            (.rect, 3, [(600, 360), (760, 470)]), (.ellipse, 4, [(780, 360), (880, 470)]),
            (.pen, 5, [(150, 330), (190, 290), (230, 340), (270, 290), (310, 330)]),
            (.marker, 2, [(70, 112), (300, 112)]), (.pixelate, 0, [(330, 60), (620, 210)]),
        ] as [(Tool, Int, [CanvasDriver.Point])] {
            let before = canvas.render()!.rgba
            hand.key(Int(tool.keyCode))
            canvas.setColor(Tool.colors[color])
            hand.drag(points)
            check("\(tool) рисуется", canvas.tool == tool && canvas.render()!.rgba != before)
        }
        check("все фигуры на месте", canvas.annotations.count == 7)
        hand.key(kVK_ANSI_Z, .command)
        check("⌘Z", canvas.annotations.count == 6)
        hand.key(kVK_ANSI_Z, [.command, .shift])
        check("⇧⌘Z", canvas.annotations.count == 7)

        hand.key(Int(Tool.rect.keyCode))
        hand.drag([(400, 250), (450, 270)], .shift)
        let square = canvas.annotations.last!.box
        check("Shift даёт квадрат", square.width == square.height, "\(square.size)")
        canvas.undo()

        hand.key(Int(Tool.text.keyCode))
        canvas.setColor(Tool.colors[0])
        canvas.setLineWidth(6)
        hand.type("Смотри сюда\nвторая строка", at: (480, 280))
        check("поле текста появилось", canvas.editor != nil)
        canvas.finishText()
        check("текст стал пометкой", canvas.annotations.last?.text == "Смотри сюда\nвторая строка" && canvas.all(NSTextView.self).isEmpty)

        // Двигаем стрелку и удаляем её.
        hand.key(Int(Tool.move.keyCode))
        let was = canvas.annotations[0].points
        hand.drag([(240, 430), (260, 440)])
        check("пометка двигается", canvas.annotations[0].points[0].x == was[0].x + 20)
        hand.key(kVK_Delete)
        check("Delete удаляет", canvas.annotations.count == 7)
        canvas.undo()
        canvas.undo()
        check("отмена возвращает стрелку на место", canvas.annotations.count == 8 && canvas.annotations[0].points == was)
    }

    private static func commands(_ desk: Desk) {
        var got: [CanvasCommand] = []
        desk.canvas.onCommand = { got.append($0) }
        desk.hand.key(kVK_ANSI_C, .command)
        desk.hand.key(kVK_ANSI_S, .command)
        desk.hand.key(kVK_ANSI_S, [.command, .shift])
        desk.hand.key(kVK_Return)
        desk.hand.key(kVK_Escape)
        check("команды с клавиатуры", got == [.copy, .save, .saveAs, .copy, .cancel], "\(got)")
    }

    /// Файл и повторное сохранение в ту же секунду.
    private static func saving(_ image: CGImage, _ out: URL) {
        let folder = out.appendingPathComponent("saved-\(UUID().uuidString)"), png = Output.png(image, scale: 2)!
        let a = try? Output.save(png: png, to: folder), b = try? Output.save(png: png, to: folder)
        let size = a.flatMap { NSImage(contentsOf: $0)?.size }
        check("сохранение не перезаписывает", a != nil && b != nil && a != b)
        check("файл открывается в размере экрана", size == NSSize(width: image.width / 2, height: image.height / 2), "\(size ?? .zero)")
        try? FileManager.default.removeItem(at: folder)
    }
}
