import AppKit
import Carbon.HIToolbox

/// Редактор: выделение, рисование, клавиатура, панели.
extension SelfTest {
    /// Холст с готовой картинкой в невидимом окне.
    private struct Desk {
        static let size = CGSize(width: 1100, height: 700)
        let image: CGImage
        let window: NSWindow
        let root: NSView
        let canvas: Canvas
        let hand: CanvasDriver
        let out: URL

        @MainActor
        init(out: URL) {
            self.out = out
            image = picture(Self.size, scale: 2) {
                for i in 0..<24 { write("Строка \(i): пример содержимого экрана, секрет 4815162342", 60, 20 + CGFloat(i) * 27, size: 16) }
            }
            window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: .borderless, backing: .buffered, defer: false)
            canvas = Canvas(image: image, size: Self.size, scale: 2, mode: .edit, hint: "Подсказка")
            root = NSView(frame: canvas.frame)
            root.addSubview(canvas)
            root.wantsLayer = true
            window.contentView = root
            hand = CanvasDriver(canvas: canvas, window: window)
        }

        /// Весь экран со слоями, как его видно.
        @MainActor
        func shoot(_ name: String) {
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            CATransaction.flush()
            let ctx = CGContext.bitmap(Int(Self.size.width) * 2, Int(Self.size.height) * 2)!
            ctx.scaleBy(x: 2, y: 2)
            root.layer?.render(in: ctx)
            ctx.makeImage()?.write(to: out.appendingPathComponent(name))
        }
    }

    static func editor(_ out: URL) {
        let desk = Desk(out: out)
        selecting(desk)
        drawing(desk)
        commands(desk)
        let final = desk.canvas.render()!
        final.write(to: out.appendingPathComponent("editor-result.png"))
        let bar = Toolbar(canvas: desk.canvas)
        bar.add(to: desk.root)
        panels(desk, bar)
        brush(desk, bar)
        panelScale(desk, bar)
        hover(desk, bar)
        retina(desk, bar, final)
        placement(bar)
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

    // MARK: Панели

    private static func panels(_ desk: Desk, _ bar: Toolbar) {
        let canvas = desk.canvas
        bar.place(around: canvas.selection!, in: Desk.size)
        desk.shoot("editor-screen.png")
        let arrow = bar.tools.all(NSButton.self).first { $0.toolTip == Tool.arrow.title }
        arrow?.performClick(nil)
        let picked = canvas.tool
        arrow?.performClick(nil)
        check("клик включает инструмент, второй выключает", picked == .arrow && canvas.tool == .move)
        let menu = bar.moreMenu()
        menu.performActionForItem(at: menu.items.firstIndex { $0.title == Tool.marker.title }!)
        check("маркер выбирается в «Ещё»", canvas.tool == .marker)
        // Клик по образцу цвета открывает выпадашку, клик по холсту закрывает.
        bar.tools.all(Swatch.self).first?.mouseDown(with: desk.hand.event(.leftMouseDown, (0, 0)))
        check("выпадашка цвета открылась", !bar.palette.isHidden && desk.root.bounds.contains(bar.palette.frame))
        desk.shoot("editor-palette.png")
        let buttons = Set(bar.all.flatMap { $0.all(NSButton.self) }.compactMap(\.toolTip))
        var commands: [CanvasCommand] = []
        canvas.onCommand = { commands.append($0) }
        bar.actions.all(NSButton.self).forEach { $0.performClick(nil) }
        check("кнопки действий отдают свои команды", commands == [.ocr, .copy, .save, .cancel] && buttons.count == 16, "\(commands), кнопок \(buttons.count)")
    }

    private static func brush(_ desk: Desk, _ bar: Toolbar) {
        let canvas = desk.canvas, hand = desk.hand
        for (i, (tool, width)) in [(Tool.arrow, 3), (.arrow, 14), (.marker, 8), (.text, 8), (.pixelate, 10)].enumerated() {
            let x = CGFloat(i) * 80
            canvas.setTool(tool)
            hand.move((500 + x, 90))
            canvas.setLineWidth(CGFloat(width))
            check("контур \(tool) \(width)", !canvas.brush.isHidden && canvas.brush.showsNumber)
            desk.root.layoutSubtreeIfNeeded()
            desk.root.write(CGRect(x: 480 + x, y: Desk.size.height - 150, width: 110, height: 110),
                             to: desk.out.appendingPathComponent("brush-\(i).png"))
        }
        hand.move((1000, 640))
        check("вне области контура нет", canvas.brush.isHidden)
        canvas.setLineWidth(6)
        canvas.setTool(.move)
        hand.click((1000, 650))
        check("выпадашка закрылась", bar.palette.isHidden)
    }

    /// Панели любого размера остаются на экране.
    private static func panelScale(_ desk: Desk, _ bar: Toolbar) {
        let canvas = desk.canvas
        bar.onResize = { bar.place(around: canvas.selection!, in: Desk.size) }
        var widths: [CGFloat] = []
        for k in [0.8, 1.0, 2.0] {
            canvas.setTool(.arrow)
            bar.setScale(k, finished: true)
            if bar.options.isHidden { bar.toggle(bar.options) }
            bar.place(around: canvas.selection!, in: Desk.size)
            widths.append(bar.tools.frame.width)
            let all = [bar.tools!, bar.actions!, bar.options!].map(\.frame)
            check("панели \(Int(k * 100))% на экране", all.allSatisfy(desk.root.bounds.contains) && Settings.shared.panelScale == k
                    && Toolbar(canvas: canvas).tools.frame.size == bar.tools.frame.size, "\(all.map(\.size))")
            desk.shoot("panels-\(Int(k * 100)).png")
        }
        // Временные панели из проверки выше перехватили щелчок по холсту.
        canvas.onMouseDown = { [weak bar] in bar?.hideDropdowns() }
        check("размер кнопок меняется", widths[0] < widths[1] && widths[2] > widths[1] * 1.9)
        bar.setScale(1.2, finished: true)
        desk.shoot("options.png")
        let cells = bar.tools.all(NSButton.self).map(\.frame.size)
        check("кнопки ровные и не вылезают", cells.allSatisfy { abs($0.width - $0.height) <= 1 && $0.height < bar.tools.frame.height },
              "\(Set(cells.map { "\($0)" }))")
    }

    /// Подсветка под мышью: события приходят так же, как от системы, через зоны слежения.
    private static func hover(_ desk: Desk, _ bar: Toolbar) {
        func hover(_ v: NSView, _ over: Bool) {
            let e = desk.hand.event(.mouseMoved, (0, 0))
            for case let h as Hover in v.trackingAreas.map(\.owner) { over ? h.mouseEntered(e) : h.mouseExited(e) }
        }
        func shade(_ v: NSView) -> CGFloat { v.layer?.backgroundColor?.alpha ?? 0 }
        let row = bar.tools.all(IconButton.self)
        let plain = row.first { !$0.isOn && $0.isEnabled }!, chosen = row.first { $0.isOn && $0.isEnabled }!
        let before = (shade(plain), shade(chosen))
        hover(chosen, true)
        let chosenOver = shade(chosen)
        hover(plain, true)
        check("под мышью кнопка подсвечена, и только одна", before.0 == 0 && shade(plain) > 0 && chosenOver > before.1 && shade(chosen) == before.1,
              "\(before) → \(shade(plain)), \(chosenOver)")
        plain.isEnabled = false
        check("неактивная кнопка не подсвечивается", shade(plain) == 0)
        plain.isEnabled = true
        if let box = bar.options.all(CheckRow.self).first {
            desk.shoot("hover-button.png")
            hover(box, true)
            desk.shoot("hover-check.png")
            hover(box, false)
        }
        bar.hide()
        check("спрятанная панель не остаётся подсвеченной", row.allSatisfy { !$0.hover.isOver })
        bar.place(around: desk.canvas.selection!, in: Desk.size)
    }

    private static func retina(_ desk: Desk, _ bar: Toolbar, _ final: CGImage) {
        bar.toggle(bar.options)
        let box = bar.options.all(CheckRow.self).first
        box?.performClick(nil)
        let small = Output.resize(final, from: 2, to: Output.scale(for: 2))
        check("галочка Retina: картинка вдвое меньше", small.width == final.width / 2 && small.height == final.height / 2,
              "\(final.width)×\(final.height) → \(small.width)×\(small.height)")
        small.write(to: desk.out.appendingPathComponent("editor-1x.png"))
        box?.performClick(nil)
        check("без галочки полный размер", Output.resize(final, from: 2, to: Output.scale(for: 2)) === final)
        bar.toggle(bar.palette)
        check("открыта только одна выпадашка", bar.options.isHidden && !bar.palette.isHidden)
        bar.hideDropdowns()
    }

    /// При любой области панели остаются на экране и не лезут друг на друга.
    private static func placement(_ bar: Toolbar) {
        var bad: [CGRect] = []
        let screen = CGSize(width: 1728, height: 1117), full = CGRect(origin: .zero, size: screen)
        for x in stride(from: 0, to: 1728, by: 96) { for y in stride(from: 0, to: 1117, by: 60) {
            for w in [5, 60, 300, 900, 1728] { for h in [5, 60, 300, 700, 1117] {
                let s = CGRect(x: x, y: y, width: w, height: h).intersection(full)
                let label = CGRect(x: min(max(s.minX, 4), 1728 - 114), y: s.minY - 30 < 4 ? s.minY + 8 : s.minY - 30, width: 110, height: 22)
                let l = ToolbarLayout(selection: s, tools: bar.tools.frame.size, actions: bar.actions.frame.size, label: label, screen: screen)
                if !full.contains(l.tools) || !full.contains(l.actions) || l.tools.intersects(l.actions) { bad.append(s) }
            } }
        } }
        check("панели всегда на месте", bad.isEmpty, "сбоев \(bad.count) \(bad.prefix(3))")
        print("      размеры панелей: \(bar.tools.frame.size), \(bar.actions.frame.size)")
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
