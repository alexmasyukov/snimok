import AppKit
import ServiceManagement
import SwiftUI

final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var folder: URL { didSet { defaults.set(folder.path, forKey: "folder") } }
    /// Сохранять картинку размером как на экране, а не в полном разрешении Retina.
    @Published var downscaleRetina: Bool { didSet { defaults.set(downscaleRetina, forKey: "downscaleRetina") } }
    @Published private var hotKeys: [Action: HotKey] = [:]

    private init() {
        downscaleRetina = defaults.bool(forKey: "downscaleRetina")
        folder = defaults.string(forKey: "folder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Screenshots")
        for action in Action.allCases {
            if let data = defaults.data(forKey: "hotkey." + action.rawValue),
               let key = try? JSONDecoder().decode(HotKey.self, from: data) {
                hotKeys[action] = key
            }
        }
    }

    func hotKey(for action: Action) -> HotKey { hotKeys[action] ?? action.defaultHotKey }

    func setHotKey(_ key: HotKey, for action: Action) {
        hotKeys[action] = key
        defaults.set(try? JSONEncoder().encode(key), forKey: "hotkey." + action.rawValue)
    }

    // Последние цвет и толщина в редакторе. Инструмент не запоминается: каждый снимок начинается со стрелки.
    var colorIndex: Int {
        get { defaults.integer(forKey: "colorIndex") }
        set { defaults.set(newValue, forKey: "colorIndex") }
    }
    /// Размер панелей редактора, 1 — исходный.
    var panelScale: CGFloat {
        get { defaults.object(forKey: "panelScale") as? CGFloat ?? 1.25 }
        set { defaults.set(newValue, forKey: "panelScale") }
    }
    var lineWidth: CGFloat {
        get { defaults.object(forKey: "lineWidth") as? CGFloat ?? 4 }
        set { defaults.set(newValue, forKey: "lineWidth") }
    }
}

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    @State private var recording: Action?
    @State private var monitor: Any?
    @State private var note = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Горячие клавиши") {
                ForEach(Action.allCases) { action in
                    LabeledContent(action.title) {
                        Button(recording == action ? "Нажми сочетание…" : settings.hotKey(for: action).title) {
                            recording == action ? stop() : start(action)
                        }
                        .frame(minWidth: 140, alignment: .trailing)
                    }
                }
                if !note.isEmpty { Text(note).foregroundStyle(.orange).font(.callout) }
            }
            Section("Сохранение") {
                LabeledContent("Папка") {
                    Button(settings.folder.lastPathComponent) { chooseFolder() }
                        .help(settings.folder.path)
                }
                Toggle("Масштабировать для Retina", isOn: $settings.downscaleRetina)
                    .help("Картинка получается того же размера, что на экране: пикселей по ширине и высоте вдвое меньше")
            }
            Section {
                Toggle("Запускать при входе в систему", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            note = "Автозапуск не изменился: \(error.localizedDescription)"
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 440)
        .onDisappear { stop() }
    }

    private func start(_ action: Action) {
        stop()
        recording = action
        note = ""
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            guard let key = HotKey(event: event) else {
                note = "Нужно сочетание с ⌘, ⌥ или ⌃"
                return nil
            }
            if let other = Action.allCases.first(where: { $0 != action && settings.hotKey(for: $0) == key }) {
                note = "\(key.title) уже занято: «\(other.title)»"
                return nil
            }
            settings.setHotKey(key, for: action)
            stop()
            if HotKeyCenter.shared.failed.contains(action) {
                note = "Система не отдала \(key.title), выбери другое"
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording != nil {
            recording = nil
            HotKeyCenter.shared.registerAll()
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.folder
        if panel.runModal() == .OK, let url = panel.url { settings.folder = url }
    }
}
