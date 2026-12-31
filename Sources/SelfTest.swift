import AppKit
import AVFoundation
import Carbon.HIToolbox
import SwiftUI

/// Проверка без доступа к экрану: `Снимок --selftest <папка>`.
enum SelfTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ info: String = "") {
        print((ok ? "ok    " : "FAIL  ") + name + (info.isEmpty ? "" : "  " + info))
        if !ok { failures += 1 }
    }

    static func run(output: URL) -> Bool {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        // Части независимы: `--part editor|scroll|ocr|video` запускает одну.
        let args = CommandLine.arguments
        let part = args.firstIndex(of: "--part").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        if part == nil || part == "editor" { editor(output); toasts(output); tabs(output) }
        if part == nil || part == "scroll" { stitching(output) }
        if part == nil || part == "ocr" { recognition() }
        if part == nil || part == "video" { video(output) }
        print(failures == 0 ? "ALL OK" : "FAILED: \(failures)")
        return failures == 0
    }

    // MARK: Картинки

    private static func picture(_ size: CGSize, scale: CGFloat, _ draw: () -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: size.height * scale)
        ctx.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    private static func write(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, color: NSColor = .black) {
        (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    }

    static func bytes(_ image: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        out.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return out
    }

    private static func save(_ image: CGImage, _ url: URL) {
        try? Output.png(image, scale: 2)?.write(to: url)
    }

    // MARK: Видео

    private static func video(_ out: URL) {
        var o = VideoOptions()
        let screen = CGSize(width: 1728, height: 1117), big = CGSize(width: 3008, height: 1692)
        let high = o.frameSize(points: screen, scale: 2), fit = o.frameSize(points: big, scale: 2)
        o.quality = .low
        let low = o.frameSize(points: screen, scale: 2)
        o.quality = .high
        o.codec = .hevc
        let hevc = o.frameSize(points: big, scale: 2)
        check("размер кадра чётный и посильный кодеку", high == CGSize(width: 3456, height: 2234) && low == CGSize(width: 1728, height: 1116)
                && fit == CGSize(width: 4096, height: 2304) && hevc == CGSize(width: 6016, height: 3384), "\(high) \(low) \(fit) \(hevc)")
        check("время записи", Recorder.clock(65) == "1:05" && Recorder.clock(3725) == "1:02:05")

        for format in VideoOptions.Format.allCases { for codec in VideoOptions.Codec.allCases { for quality in VideoOptions.Quality.allCases {
            let options = VideoOptions(format: format, codec: codec, quality: quality, fps: 60)
            let size = options.frameSize(points: CGSize(width: 65, height: 81), scale: 2)
            let url = out.appendingPathComponent("video-\(codec)-\(quality).\(format)")
            try? FileManager.default.removeItem(at: url)
            let done = DispatchSemaphore(value: 0)
            var info = ""
            var ok = false
            Task.detached {
                defer { done.signal() }
                do {
                    let writer = try VideoWriter(url: url, size: size, options: options)
                    var buffer: CVPixelBuffer?
                    CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
                    // Экран замер на третьем кадре, а остановили через две секунды.
                    for i in 0..<3 { writer.add(buffer!, at: CMTime(value: 6000 + Int64(i), timescale: 60)) }
                    _ = try await writer.finish(at: CMTime(value: 6120, timescale: 60))
                    let asset = AVURLAsset(url: url), track = try await asset.loadTracks(withMediaType: .video)[0]
                    let seconds = try await asset.load(.duration).seconds, real = try await track.load(.naturalSize)
                    let kind = try await track.load(.formatDescriptions)[0].mediaSubType
                    ok = abs(seconds - 2) < 0.05 && real == size && kind == (codec == .h264 ? .h264 : .hevc)
                    info = "\(seconds) с, \(real), \(kind)"
                } catch { info = "\(error)" }
            }
            done.wait()
            check("видео \(format) \(codec) \(quality)", ok, info)
        } } }
    }

    // MARK: Уведомления

    private static func toasts(_ out: URL) {
        let area = CGRect(x: -300, y: 70, width: 1728, height: 1010), size = CGSize(width: 400, height: 90)
        let frames = Toast.Place.allCases.map { CGRect(origin: $0.origin(size, in: area), size: size) }
        check("уведомления внутри экрана в 8 разных местах", frames.allSatisfy(area.contains)
                && Set(frames.map { "\($0.origin)" }).count == 8)
        let top = Toast.Place.topLeft.origin(size, in: area), bottom = Toast.Place.bottomRight.origin(size, in: area)
        check("верх и низ не перепутаны", top == CGPoint(x: -276, y: 966) && bottom == CGPoint(x: 1004, y: 94), "\(top) \(bottom)")

        check("звуки скриншота на месте", Shutter.allCases.allSatisfy { ($0.sound != nil) == ($0 != .none) },
              Shutter.allCases.filter { $0.sound == nil }.map(\.rawValue).joined(separator: ", "))
        let saved = UserDefaults.standard.object(forKey: "panelScale")
        defer { UserDefaults.standard.set(saved, forKey: "panelScale") }
        for k in [1.2, 2.0] {
            Settings.shared.panelScale = k
            let view = NSHostingView(rootView: SettingsView(tab: .shots))
            view.frame = CGRect(origin: .zero, size: SettingsView.size)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            RunLoop.main.run(until: Date() + 0.4)
            func bars(_ v: NSView) -> [Bar] { v.subviews.flatMap { ($0 as? Bar).map { [$0] } ?? bars($0) } }
            let bar = bars(view).first
            check("образец панели \(Int(k * 100))% помещается в настройках",
                  bar.map { $0.superview!.bounds.contains($0.frame) } ?? false, "\(bar?.frame ?? .zero)")
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return check("окно настроек", false) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("settings-\(Int(k * 100)).png"))
        }
    }

    /// Вкладки настроек, как их видно без прокрутки.
    private static func tabs(_ out: URL) {
        let hud = Recorder.panels(NSScreen.screens[0], CGRect(x: 200, y: 200, width: 600, height: 300), framed: false,
                                  NSTextField(labelWithString: "1:02:05"), target: nil)
        if let v = hud.controls.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("recording.png"))
        }
        hud.close()
        let prompt = RecordPrompt(screen: NSScreen.screens[0], rect: CGRect(x: 200, y: 200, width: 1280, height: 720), onStart: {}, onCancel: {})
        if let v = prompt.region?.controls.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("record-prompt.png"))
        }
        prompt.close()
        for tab in SettingsView.Tab.allCases {
            let view = NSHostingView(rootView: SettingsView(tab: tab))
            view.frame = CGRect(origin: .zero, size: SettingsView.size)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            RunLoop.main.run(until: Date() + 0.4)
            func scrolls(_ v: NSView) -> [NSScrollView] { v.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrolls($0) } }
            let tall = scrolls(view).compactMap(\.documentView?.frame.height).max() ?? 0, seen = scrolls(view).first?.contentSize.height ?? 0
            check("вкладка «\(tab.rawValue)» без прокрутки", tall > 0 && tall <= seen + 1, "\(tall) из \(seen)")
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("tab-\(tab).png"))
        }
    }

    // MARK: Редактор

    private static func editor(_ out: URL) {
        let savedWidth = Settings.shared.lineWidth
        let savedRetina = Settings.shared.downscaleRetina
        let savedScale = UserDefaults.standard.object(forKey: "panelScale")
        UserDefaults.standard.removeObject(forKey: "panelScale")
        defer {
            Settings.shared.lineWidth = savedWidth
            UserDefaults.standard.set(savedScale, forKey: "panelScale")
            Settings.shared.downscaleRetina = savedRetina
        }
        Settings.shared.downscaleRetina = false
        let size = CGSize(width: 1100, height: 700)
        let image = picture(size, scale: 2) {
            for i in 0..<24 { write("Строка \(i): пример содержимого экрана, секрет 4815162342", 60, 20 + CGFloat(i) * 27, size: 16) }
        }
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        let canvas = Canvas(image: image, size: size, scale: 2, mode: .edit, hint: "Подсказка")
        let root = NSView(frame: canvas.frame)
        root.addSubview(canvas)
        root.wantsLayer = true
        window.contentView = root
        var commands: [CanvasCommand] = []
        canvas.onCommand = { commands.append($0) }

        func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: size.height - y), modifierFlags: flags, timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func drag(_ pts: [(CGFloat, CGFloat)], _ flags: NSEvent.ModifierFlags = []) {
            canvas.mouseDown(with: event(.leftMouseDown, pts[0].0, pts[0].1, flags))
            for p in pts.dropFirst() { canvas.mouseDragged(with: event(.leftMouseDragged, p.0, p.1, flags)) }
            canvas.mouseUp(with: event(.leftMouseUp, pts.last!.0, pts.last!.1, flags))
        }
        func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
            // Буква намеренно русская: сочетания должны работать в любой раскладке.
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: "ы",
                                     charactersIgnoringModifiers: "ы", isARepeat: false, keyCode: UInt16(code))!
            if !canvas.performKeyEquivalent(with: e) { canvas.keyDown(with: e) }
        }

        func fresh() -> Tool { Canvas(image: image, size: size, scale: 2, mode: .edit).tool }
        canvas.setTool(.ellipse)
        check("новый снимок всегда начинается со стрелки", fresh() == .arrow)
        canvas.setTool(.move)

        drag([(100, 100)])
        check("клик сам ничего не выделяет", canvas.selection == nil)
        canvas.clearSelection()
        drag([(800, 500), (400, 300), (50, 40)])
        check("выделение справа налево", canvas.selection == CGRect(x: 50, y: 40, width: 750, height: 460))
        drag([(800, 500), (900, 560)])
        check("растягивание за угол", canvas.selection == CGRect(x: 50, y: 40, width: 850, height: 520), "\(canvas.selection!)")
        drag([(300, 300), (310, 305)])
        check("перемещение области", canvas.selection == CGRect(x: 60, y: 45, width: 850, height: 520), "\(canvas.selection!)")
        // За плашку и рамку область таскается даже с включённой стрелкой.
        key(Int(Tool.arrow.keyCode))
        let grip = canvas.labelFrame!.integral.insetBy(dx: 5, dy: 5)
        drag([(grip.minX, grip.minY), (grip.minX + 30, grip.minY + 20)])
        check("перетаскивание за плашку размера", canvas.selection == CGRect(x: 90, y: 65, width: 850, height: 520), "\(canvas.selection!)")
        drag([(300, 65), (270, 45)])
        check("перетаскивание за рамку", canvas.selection == CGRect(x: 60, y: 45, width: 850, height: 520) && canvas.annotations.isEmpty)
        key(Int(Tool.move.keyCode))
        let clean = canvas.render()!
        check("размер в пикселях", clean.width == 1700 && clean.height == 1040)
        check("без пометок совпадает с оригиналом",
              bytes(clean) == bytes(image.cropping(to: CGRect(x: 120, y: 90, width: 1700, height: 1040))!))

        let palette = Toolbar.colors
        for (tool, color, pts) in [
            (Tool.arrow, 0, [(150, 480), (330, 380)]), (.line, 1, [(400, 480), (560, 380)]),
            (.rect, 3, [(600, 360), (760, 470)]), (.ellipse, 4, [(780, 360), (880, 470)]),
            (.pen, 5, [(150, 330), (190, 290), (230, 340), (270, 290), (310, 330)]),
            (.marker, 2, [(70, 112), (300, 112)]), (.pixelate, 0, [(330, 60), (620, 210)]),
        ] as [(Tool, Int, [(CGFloat, CGFloat)])] {
            let before = bytes(canvas.render()!)
            key(Int(tool.keyCode))
            canvas.setColor(palette[color])
            drag(pts)
            check("\(tool) рисуется", canvas.tool == tool && bytes(canvas.render()!) != before)
        }
        check("все фигуры на месте", canvas.annotations.count == 7)
        let n = canvas.annotations.count
        key(kVK_ANSI_Z, .command)
        check("⌘Z", canvas.annotations.count == n - 1)
        key(kVK_ANSI_Z, [.command, .shift])
        check("⇧⌘Z", canvas.annotations.count == n)

        key(Int(Tool.rect.keyCode))
        drag([(400, 250), (450, 270)], .shift)
        let square = canvas.annotations.last!.box
        check("Shift даёт квадрат", square.width == square.height, "\(square.size)")
        canvas.undo()

        key(Int(Tool.text.keyCode))
        canvas.setColor(palette[0])
        canvas.setLineWidth(6)
        canvas.mouseDown(with: event(.leftMouseDown, 480, 280))
        canvas.mouseUp(with: event(.leftMouseUp, 480, 280))
        let field = canvas.subviews.compactMap { $0 as? NSTextView }.first
        field?.insertText("Смотри сюда\nвторая строка", replacementRange: NSRange(location: 0, length: 0))
        check("поле текста появилось", field != nil)
        let final = canvas.render()!
        check("текст стал пометкой", canvas.annotations.last?.text == "Смотри сюда\nвторая строка" && !canvas.subviews.contains { $0 is NSTextView })
        save(final, out.appendingPathComponent("editor-result.png"))

        // Двигаем стрелку и удаляем её.
        key(Int(Tool.move.keyCode))
        let was = canvas.annotations[0].points
        drag([(240, 430), (260, 440)])
        check("пометка двигается", canvas.annotations[0].points[0].x == was[0].x + 20)
        key(kVK_Delete)
        check("Delete удаляет", canvas.annotations.count == n)
        canvas.undo()

        key(kVK_ANSI_C, .command)
        key(kVK_ANSI_S, .command)
        key(kVK_ANSI_S, [.command, .shift])
        key(kVK_Return)
        key(kVK_Escape)
        check("команды с клавиатуры", commands == [.copy, .save, .saveAs, .copy, .cancel], "\(commands)")

        let bar = Toolbar(canvas: canvas)
        bar.add(to: root)
        func shoot(_ name: String) {
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            CATransaction.flush()
            let ctx = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.scaleBy(x: 2, y: 2)
            root.layer?.render(in: ctx)
            ctx.makeImage().map { save($0, out.appendingPathComponent(name)) }
        }
        bar.place(around: canvas.selection!, in: size)
        shoot("editor-screen.png")
        func buttons(_ v: NSView) -> [NSButton] { v.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
        let arrow = buttons(bar.tools).first { $0.tag == Tool.arrow.rawValue && $0.toolTip == Tool.arrow.title }
        arrow?.performClick(nil)
        let picked = canvas.tool
        arrow?.performClick(nil)
        check("клик включает инструмент, второй выключает", picked == .arrow && canvas.tool == .move)
        let menu = bar.moreMenu()
        menu.performActionForItem(at: menu.items.firstIndex { $0.tag == Tool.marker.rawValue }!)
        check("маркер выбирается в «Ещё»", canvas.tool == .marker)
        // Клик по образцу цвета открывает выпадашку, клик по холсту закрывает.
        bar.tools.subviews[0].subviews.first { $0.toolTip == "Цвет и толщина" }?
            .mouseDown(with: event(.leftMouseDown, 0, 0))
        check("выпадашка цвета открылась", !bar.palette.isHidden && root.bounds.contains(bar.palette.frame))
        shoot("editor-palette.png")
        for (i, (tool, width)) in [(Tool.arrow, 3), (.arrow, 14), (.marker, 8), (.text, 8), (.pixelate, 10)].enumerated() {
            canvas.setTool(tool)
            canvas.mouseMoved(with: event(.mouseMoved, 500 + CGFloat(i) * 80, 90))
            canvas.setLineWidth(CGFloat(width))
            check("контур \(tool) \(width)", !canvas.brush.isHidden && canvas.brush.showsNumber)
            root.layoutSubtreeIfNeeded()
            let r = CGRect(x: 480 + CGFloat(i) * 80, y: size.height - 150, width: 110, height: 110)
            if let rep = root.bitmapImageRepForCachingDisplay(in: r) {
                root.cacheDisplay(in: r, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("brush-\(i).png"))
            }
        }
        canvas.mouseMoved(with: event(.mouseMoved, 1000, 640))
        check("вне области контура нет", canvas.brush.isHidden)
        canvas.setLineWidth(6)
        canvas.setTool(.move)
        canvas.mouseDown(with: event(.leftMouseDown, 1000, 650))
        canvas.mouseUp(with: event(.leftMouseUp, 1000, 650))
        check("выпадашка закрылась", bar.palette.isHidden)

        // Панели при любой области остаются на экране и не лезут друг на друга.
        bar.onResize = { bar.place(around: canvas.selection!, in: size) }
        var widths: [CGFloat] = []
        for k in [0.8, 1.0, 2.0] as [CGFloat] {
            canvas.setTool(.arrow)
            bar.setScale(k, finished: true)
            if bar.options.isHidden { bar.toggle(bar.options) }
            bar.place(around: canvas.selection!, in: size)
            widths.append(bar.tools.frame.width)
            let all = [bar.tools, bar.actions, bar.options].map(\.frame)
            check("панели \(Int(k * 100))% на экране", all.allSatisfy(root.bounds.contains) && Settings.shared.panelScale == k
                    && Toolbar(canvas: canvas).tools.frame.size == bar.tools.frame.size, "\(all.map(\.size))")
            shoot("panels-\(Int(k * 100)).png")
        }
        check("размер кнопок меняется", widths[0] < widths[1] && widths[2] > widths[1] * 1.9)
        bar.setScale(1.2, finished: true)
        shoot("options.png")
        let cells = buttons(bar.tools).map(\.frame.size)
        check("кнопки ровные и не вылезают", cells.allSatisfy { abs($0.width - $0.height) <= 1 && $0.height < bar.tools.frame.height }, "\(Set(cells.map { "\($0)" }))")
        // Подсветка под мышью: события приходят так же, как от системы, через зоны слежения.
        func hover(_ v: NSView, _ over: Bool) {
            let e = event(.mouseMoved, 0, 0)
            for case let h as Hover in v.trackingAreas.map(\.owner) { over ? h.mouseEntered(e) : h.mouseExited(e) }
        }
        func shade(_ v: NSView) -> CGFloat { v.layer?.backgroundColor?.alpha ?? 0 }
        let row = buttons(bar.tools).compactMap { $0 as? IconButton }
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
        if let box = buttons(bar.options).first(where: { $0 is CheckRow }) {
            shoot("hover-button.png")
            hover(box, true)
            shoot("hover-check.png")
            hover(box, false)
        }
        bar.hide()
        check("спрятанная панель не остаётся подсвеченной", row.allSatisfy { !$0.hover.isOver })
        bar.place(around: canvas.selection!, in: size)
        bar.toggle(bar.options)
        let check2x = buttons(bar.options).first { $0 is CheckRow }
        check2x?.performClick(nil)
        let small = Output.finalize(final, scale: 2)
        check("галочка Retina: картинка вдвое меньше", small.image.width == final.width / 2 && small.image.height == final.height / 2
                && small.scale == 1, "\(final.width)×\(final.height) → \(small.image.width)×\(small.image.height)")
        save(small.image, out.appendingPathComponent("editor-1x.png"))
        check2x?.performClick(nil)
        check("без галочки полный размер", Output.finalize(final, scale: 2).image === final)
        bar.toggle(bar.palette)
        check("открыта только одна выпадашка", bar.options.isHidden && !bar.palette.isHidden)
        bar.hideDropdowns()

        var bad: [CGRect] = []
        let screen = CGSize(width: 1728, height: 1117), full = CGRect(origin: .zero, size: screen)
        for x in stride(from: 0, to: 1728, by: 96) { for y in stride(from: 0, to: 1117, by: 60) {
            for w in [5, 60, 300, 900, 1728] { for h in [5, 60, 300, 700, 1117] {
                let s = CGRect(x: x, y: y, width: w, height: h).intersection(full)
                let label = CGRect(x: min(max(s.minX, 4), 1728 - 114), y: s.minY - 30 < 4 ? s.minY + 8 : s.minY - 30, width: 110, height: 22)
                let f = Toolbar.frames(selection: s, tools: bar.tools.frame.size, actions: bar.actions.frame.size,
                                       label: label, screen: screen)
                if !full.contains(f.tools) || !full.contains(f.actions) || f.tools.intersects(f.actions) { bad.append(s) }
            } }
        } }
        check("панели всегда на месте", bad.isEmpty, "сбоев \(bad.count) \(bad.prefix(3))")
        print("      размеры панелей: \(bar.tools.frame.size), \(bar.actions.frame.size)")

        // Файл и повторное сохранение в ту же секунду.
        let dir = out.appendingPathComponent("saved-\(UUID().uuidString)")
        let a = try? Output.save(final, scale: 2, to: dir), b = try? Output.save(final, scale: 2, to: dir)
        check("сохранение не перезаписывает", a != nil && b != nil && a != b)
    }

    // MARK: Прокрутка

    private static func stitching(_ out: URL) {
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
                let x = bytes(result.cropping(to: area)!), y = bytes(expected.cropping(to: area)!)
                let bad = zip(x, y).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 40 ? 1 : 0) }
                check("склейка: \(name), содержимое", Double(bad) / Double(x.count) < 0.0005, "отличается \(bad) из \(x.count)")
            }
            save(result, out.appendingPathComponent(fixed ? "scroll-fixed.png" : "scroll-plain.png"))
        }
        let s = Stitcher()
        _ = s.add(page(false, 0, height: view))
        check("склейка: слишком большой рывок замечен", s.add(page(false, 1500, height: view)) == .lost)
        check("склейка: после возврата продолжает", s.add(page(false, 200, height: view)) == .moved)
    }

    // MARK: Распознавание

    private static func recognition() {
        struct Broken: Error {}
        var tries: [Int] = []
        let value = try? OCR.retrying(pause: 0) { n -> String in
            tries.append(n)
            if n < 2 { throw Broken() }
            return "готово"
        }
        check("OCR: два сбоя подряд не мешают", value == "готово" && tries == [0, 1, 2])
        check("OCR: постоянная ошибка не прячется", (try? OCR.retrying(pause: 0) { _ -> String in throw Broken() }) == nil)
        let started = Date()
        OCR.warmUp()
        print("      прогрев: \(String(format: "%.1f", Date().timeIntervalSince(started))) с")
        for (text, size) in [("Ок", 11), ("Нет", 11), ("Save", 11), ("npm run build", 11), ("Ошибка 404: страница не найдена", 13)] as [(String, CGFloat)] {
            for dark in [false, true] {
                let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
                let image = picture(CGSize(width: ceil(width) + 6, height: size + 8), scale: 1) {
                    if dark {
                        NSColor(white: 0.12, alpha: 1).setFill()
                        CGRect(x: 0, y: 0, width: 1000, height: 100).fill()
                    }
                    write(text, 3, 2, size: size, color: dark ? NSColor(white: 0.75, alpha: 1) : .black)
                }
                let got: String
                do { got = try OCR.recognize(image) } catch { got = "ошибка: \(error)" }
                check("OCR \(dark ? "тёмный" : "светлый") «\(text)»", got == text, got == text ? "" : "получено «\(got)»")
            }
        }
        let blank = picture(CGSize(width: 200, height: 100), scale: 1) {}
        check("OCR: на пустом месте пусто", (try? OCR.recognize(blank)) == "")
    }
}
