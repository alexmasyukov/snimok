import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Настройки: хранение, раскладки клавиш, запись сочетаний и вид окна.
extension SelfTest {
    static func settings(_ out: URL) {
        storage()
        hotKeyLayouts()
        hotKeyRecording()
        tabs(out)
        panelSample(out)
    }

    // MARK: Хранение

    private static let domain = "local.snimok.selftest"
    private static func clear(_ defaults: UserDefaults) { defaults.removePersistentDomain(forName: domain) }

    /// Своё пустое хранилище, чтобы не трогать настройки пользователя.
    private static func emptyDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: domain)!
        clear(defaults)
        return defaults
    }

    /// Настройки переживают перезапуск и читаются из файлов прошлых версий. Настройки пользователя не участвуют.
    private static func storage() {
        check("проверка не трогает настройки пользователя", Settings.shared.defaults == nil)
        let defaults = emptyDefaults()
        defer { clear(defaults) }
        let fresh = Settings(defaults: defaults)
        check("настройки по умолчанию", fresh.panelScale == 1.2 && fresh.hidesDockIcon && !fresh.downscaleRetina && fresh.toastPlace == .bottom
                && fresh.shutter == .none && fresh.video == VideoOptions() && fresh.lineWidth == 4 && fresh.folder.lastPathComponent == "Screenshots")
        var changes = 0
        let watch = fresh.objectWillChange.sink { changes += 1 }
        let key = HotKey(keyCode: 3, modifiers: 256)
        fresh.folder = URL(fileURLWithPath: "/tmp/Снимки")
        fresh.downscaleRetina = true
        fresh.shutter = .pop
        fresh.toastPlace = .topRight
        fresh.hidesDockIcon = false
        fresh.panelScale = 7
        fresh.lineWidth = 9.5
        fresh.colorIndex = 6
        fresh.video.fps = 60
        fresh.setHotKey(key, for: .ocr)
        watch.cancel()
        check("окно настроек узнаёт о каждом изменении", changes == 10, "\(changes)")
        let again = Settings(defaults: defaults)
        check("настройки переживают перезапуск", again.folder.path == "/tmp/Снимки" && again.downscaleRetina && again.shutter == .pop
                && again.toastPlace == .topRight && !again.hidesDockIcon && again.panelScale == 2 && again.lineWidth == 9.5
                && again.colorIndex == 6 && again.video.fps == 60 && again.hotKey(for: .ocr) == key && again.hotKey(for: .area) == HotKeyLayout.shiftCommand.hotKey(for: .area))

        // Вид, в котором настройки писала версия 1.0.0.
        clear(defaults)
        defaults.set("/tmp/Старая", forKey: "folder")
        defaults.set("topLeft", forKey: "toastPlace")
        defaults.set(1.5, forKey: "panelScale")
        defaults.set(Data(#"{"format":"mov","codec":"hevc","quality":"low","fps":60,"showsCursor":false,"showsClicks":true,"systemAudio":true}"#.utf8), forKey: "video")
        defaults.set(Data(#"{"keyCode":3,"modifiers":256}"#.utf8), forKey: "hotkey.ocr")
        let old = Settings(defaults: defaults)
        check("настройки версии 1.0.0 читаются", old.folder.path == "/tmp/Старая" && old.toastPlace == .topLeft && old.panelScale == 1.5
                && old.video == VideoOptions(format: .mov, codec: .hevc, quality: .low, fps: 60, showsCursor: false, systemAudio: true)
                && old.hotKey(for: .ocr) == key)
        check("свои клавиши прошлых версий остаются", old.hotKeyLayout == .basic && old.hotKey(for: .area).title == "⇧⌘9")
    }

    // MARK: Клавиши

    /// Две раскладки: по умолчанию ⇧⌘ с буквами, правки в одной не задевают другую.
    private static func hotKeyLayouts() {
        let defaults = emptyDefaults()
        defer { clear(defaults) }
        for layout in HotKeyLayout.allCases {
            let titles = Action.allCases.map { layout.hotKey(for: $0).title }
            check("раскладка «\(layout.title)» без повторов", Set(titles).count == titles.count, titles.joined(separator: " "))
        }
        let keys = Action.allCases.map { HotKeyLayout.shiftCommand.hotKey(for: $0) }
        let editor = [kVK_ANSI_Z, kVK_ANSI_S, kVK_ANSI_A].map(UInt32.init)
        check("в раскладке ⇧⌘ все сочетания с ⇧⌘ и не заняты редактором", keys.allSatisfy {
            $0.modifiers == UInt32(cmdKey | shiftKey) && !editor.contains($0.keyCode)
        })

        defaults.set("/tmp/Старая", forKey: "folder") // прошлая версия стояла, но клавиши в ней не меняли
        let settings = Settings(defaults: defaults), own = HotKey(keyCode: kVK_ANSI_J, modifiers: cmdKey | controlKey)
        check("по умолчанию раскладка ⇧⌘", settings.hotKeyLayout == .shiftCommand
                && settings.hotKey(for: .area).title == "⇧⌘X" && settings.hotKey(for: .ocr).title == "⇧⌘C")
        settings.setHotKey(own, for: .area)
        let next = Settings(defaults: defaults)
        check("своё сочетание не меняет раскладку", next.hotKeyLayout == .shiftCommand && next.hotKey(for: .area) == own)
        next.hotKeyLayout = .basic
        check("в базовой раскладке свои клавиши", next.hotKey(for: .area).title == "⇧⌘9" && next.hotKey(for: .table).title == "⌥⌘8")
        next.setHotKey(HotKey(keyCode: kVK_F5, modifiers: 0), for: .ocr)
        let last = Settings(defaults: defaults)
        check("выбор раскладки переживает перезапуск", last.hotKeyLayout == .basic && last.hotKey(for: .ocr).title == "F5")
        last.hotKeyLayout = .shiftCommand
        check("переключение ничего не теряет", last.hotKey(for: .area) == own && last.hotKey(for: .ocr).title == "⇧⌘C")
    }

    /// Новое сочетание записывается, а неподходящее объясняется и не портит прежнее.
    private static func hotKeyRecording() {
        let recorder = HotKeyRecorder.shared, settings = Settings.shared, window = NSWindow()
        func press(_ code: Int, _ flags: NSEvent.ModifierFlags = []) { recorder.take(.key(code, "ы", in: window, flags)) }
        recorder.start(.area)
        press(kVK_ANSI_J)
        let bare = recorder.note
        press(kVK_ANSI_C, [.command, .shift])
        check("занятое или голое сочетание не записывается", bare == "Нужно сочетание с ⌘, ⌥ или ⌃" && recorder.recording == .area
                && recorder.note == "⇧⌘C уже занято: «Распознать текст»" && settings.hotKey(for: .area).title == "⇧⌘X", recorder.note)
        press(kVK_Escape)
        let canceled = recorder.recording == nil && settings.hotKey(for: .area).title == "⇧⌘X"
        recorder.toggle(.area)
        press(kVK_ANSI_J, [.command, .control])
        check("новое сочетание записывается, Esc отменяет", canceled && recorder.recording == nil && recorder.note.isEmpty
                && HotKeyCenter.shared.active[.area]?.title == "⌃⌘J", "\(settings.hotKey(for: .area).title) \(recorder.note)")
        settings.setHotKey(HotKeyLayout.shiftCommand.hotKey(for: .area), for: .area)
        HotKeyCenter.shared.unregisterAll()
    }

    // MARK: Окно

    /// Вкладки настроек, как их видно без прокрутки.
    private static func tabs(_ out: URL) {
        for tab in SettingsView.Tab.allCases {
            let view = window(tab), scrolls = view.all(NSScrollView.self)
            let tall = scrolls.compactMap(\.documentView?.frame.height).max() ?? 0, seen = scrolls.first?.contentSize.height ?? 0
            check("вкладка «\(tab.rawValue)» без прокрутки", tall > 0 && tall <= seen + 1, "\(tall) из \(seen)")
            view.write(to: out.appendingPathComponent("tab-\(tab).png"))
        }
    }

    private static func panelSample(_ out: URL) {
        defer { Settings.shared.panelScale = 1.2 }
        for k in [1.2, 2.0] {
            Settings.shared.panelScale = k
            let view = window(.shots), bar = view.all(Bar.self).first
            check("образец панели \(Int(k * 100))% помещается в настройках",
                  bar.map { $0.superview!.bounds.contains($0.frame) } ?? false, "\(bar?.frame ?? .zero)")
            view.write(to: out.appendingPathComponent("settings-\(Int(k * 100)).png"))
        }
    }

    /// Окно живёт, пока живёт вид: без окна SwiftUI ничего не раскладывает.
    private static func window(_ tab: SettingsView.Tab) -> NSView {
        let view = NSHostingView(rootView: SettingsView(tab: tab))
        view.frame = CGRect(origin: .zero, size: SettingsView.size)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        RunLoop.main.run(until: Date() + 0.4)
        shown.append(window)
        return view
    }

    private static var shown: [NSWindow] = []
}
