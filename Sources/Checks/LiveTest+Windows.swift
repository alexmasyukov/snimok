import AppKit

/// Окно настроек, значок в Dock и уведомления.
extension LiveTest {
    /// Первый раз по центру, потом там, где оставили.
    func settingsPlace(_ key: String) async throws {
        UserDefaults.standard.removeObject(forKey: key)
        let area = NSScreen.current.visibleFrame
        let first = SettingsWindow()
        first.show()
        try await Task.sleep(for: .milliseconds(300))
        let f = first.window.frame
        check("настройки открываются по центру", abs(f.midX - area.midX) <= 1 && abs(f.midY - area.midY) <= 1, "\(f) на \(area)")
        first.window.setFrameOrigin(CGPoint(x: f.minX - 150, y: f.minY + 20))
        let moved = first.window.frame
        first.window.close()
        first.window.setFrameAutosaveName("")
        let second = SettingsWindow()
        second.show()
        try await Task.sleep(for: .milliseconds(200))
        check("настройки помнят своё место", second.window.frame == moved, "\(second.window.frame), оставили \(moved)")
        second.window.close()
        second.window.setFrameAutosaveName("")
    }

    /// Своё окно настроек: место пользователя оно не запоминает.
    private func withSettings(_ body: (SettingsWindow) async throws -> Void) async throws {
        let settings = SettingsWindow()
        settings.show()
        try await Task.sleep(for: .milliseconds(200))
        try await body(settings)
        settings.window.close()
        settings.window.setFrameAutosaveName("")
    }

    /// Окно настроек каждый раз выходит вперёд, даже если активно другое приложение.
    func settingsComeToFront() async throws {
        let app = SettingsWindow()
        var result = ""
        for _ in 0..<6 {
            NSApp.deactivate()
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
            try await Task.sleep(for: .milliseconds(250))
            app.show()
            try await Task.sleep(for: .milliseconds(350))
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let top = list.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowNumber as String] as? Int
            let w = app.window
            result += top == w.windowNumber ? (w.isKeyWindow ? "+" : "k") : "-"
            if result.count % 2 == 0 { w.close() } // то открываем заново, то поверх уже открытого
        }
        app.window.close()
        app.window.setFrameAutosaveName("")
        check("настройки всегда впереди и с клавиатурой", result == "++++++", result)
    }

    /// Выбор раскладки в открытом окне настроек сразу меняет горячие клавиши.
    func hotKeyLayouts() async throws {
        let center = HotKeyCenter.shared, recorder = HotKeyRecorder.shared, layout = Settings.shared.hotKeyLayout
        var wrong: [String] = [], isOff = false
        try await withSettings { _ in
            for next in [HotKeyLayout.basic, .shiftCommand] {
                Settings.shared.hotKeyLayout = next
                try await Task.sleep(for: .milliseconds(200))
                if !Action.allCases.allSatisfy({ center.active[$0] == next.hotKey(for: $0) }) {
                    wrong.append("\(next.title): \(center.active.values.map(\.title).sorted().joined(separator: " "))")
                }
            }
            Settings.shared.hotKeyLayout = layout
            // Пока ждём новое сочетание, старые выключены. Закрытое окно не должно оставить их такими.
            recorder.start(.area)
            isOff = center.active.isEmpty
        }
        try await Task.sleep(for: .milliseconds(200))
        let isBack = center.active.count == Action.allCases.count && recorder.recording == nil
        center.unregisterAll()
        check("выбор раскладки сразу меняет горячие клавиши", wrong.isEmpty, wrong.joined(separator: ", "))
        check("закрытое окно настроек возвращает горячие клавиши", isOff && isBack, "выключились \(isOff), вернулись \(isBack)")
    }

    /// Значок в Dock появляется и прячется, а окно настроек остаётся впереди.
    func dockIcon() async throws {
        let hidden = NSApp.activationPolicy() == .accessory
        try await withSettings { settings in
            Dock.apply(hidden: false)
            try await Task.sleep(for: .milliseconds(400))
            let shown = NSApp.activationPolicy() == .regular && NSApp.mainMenu?.items.isEmpty == false && settings.window.isKeyWindow
            Dock.apply(hidden: true)
            try await Task.sleep(for: .milliseconds(400))
            check("значок в Dock включается и прячется", hidden && shown && NSApp.activationPolicy() == .accessory
                    && NSApp.mainMenu?.items.isEmpty != false && settings.window.isVisible && settings.window.isKeyWindow,
                  "до \(hidden), со значком \(shown), после: режим \(NSApp.activationPolicy().rawValue), меню \(NSApp.mainMenu?.items.count ?? 0), окно \(settings.window.isKeyWindow)")
        }
    }

    /// Сообщения встают на выбранное место, пример живёт вместе с настройками.
    func toasts() async throws {
        let place = Settings.shared.toastPlace
        let area = NSScreen.current.visibleFrame
        var wrong: [String] = []
        for p in Toast.Place.allCases {
            Settings.shared.toastPlace = p
            Toast.show("Проверка")
            try await Task.sleep(for: .milliseconds(60))
            let f = Toast.frame ?? .zero
            if f.isEmpty || !area.contains(f) || f.origin != p.origin(f.size, in: area) { wrong.append("\(p) \(f)") }
        }
        Settings.shared.toastPlace = .top
        Toast.isPreviewing = true
        Toast.show("Проверка", seconds: 0.1)
        try await Task.sleep(for: .milliseconds(300))
        let back = Toast.text == Toast.previewText
        Toast.hide()
        let hidden = Toast.frame == nil
        Toast.resumePreview()
        let resumed = Toast.frame != nil
        Toast.isPreviewing = false
        check("пример уведомления висит, пока открыты настройки", back && hidden && resumed && Toast.frame == nil)
        Settings.shared.toastPlace = place
        check("уведомление встаёт в каждую из 8 точек", wrong.isEmpty, wrong.joined(separator: ", "))
    }
}
