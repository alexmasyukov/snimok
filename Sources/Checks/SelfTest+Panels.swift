import AppKit

/// Панели редактора: кнопки, контур толщины, размер, подсветка и место на экране.
extension SelfTest {
    static func panels(_ desk: Desk, _ final: CGImage) {
        let bar = Toolbar(canvas: desk.canvas)
        bar.add(to: desk.root)
        clicks(desk, bar)
        brush(desk, bar)
        panelScale(desk, bar)
        hover(desk, bar)
        retina(desk, bar, final)
        placement(bar)
    }

    private static func clicks(_ desk: Desk, _ bar: Toolbar) {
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
            let all = [bar.tools, bar.actions, bar.options].map(\.frame)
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
}
