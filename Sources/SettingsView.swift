import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    /// Размер, при котором всё видно без прокрутки.
    static let size = CGSize(width: 440, height: 640)

    @ObservedObject var settings = Settings.shared
    @State private var recording: Action?
    @State private var monitor: Any?
    @State private var note = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    enum Tab: String, CaseIterable, Identifiable {
        case general = "Общие", shots = "Скриншоты", video = "Видео"
        var id: String { rawValue }
    }
    @State var tab = Tab.general

    var body: some View {
        VStack(spacing: 0) {
            Picker("Раздел", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            Form {
                switch tab {
                case .general:
                    keys
                    notifications
                    system
                case .shots:
                    saving
                    panels
                case .video:
                    VideoSettings(options: $settings.video, folder: $settings.videoFolder)
                }
            }
            .formStyle(.grouped)
        }
        .onChange(of: tab) { stop() }
        .onDisappear { stop() }
    }

    private var keys: some View {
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
    }

    private var saving: some View {
        Section("Сохранение") {
            FolderRow(folder: $settings.folder)
            Toggle("Масштабировать для Retina", isOn: $settings.downscaleRetina)
                .help("Картинка получается того же размера, что на экране: пикселей по ширине и высоте вдвое меньше")
            Picker("Звук при скриншоте", selection: $settings.shutter) {
                ForEach(Shutter.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: settings.shutter) { _, sound in sound.play() }
        }
    }

    private var system: some View {
        Section {
            Toggle("Скрывать значок из Dock", isOn: $settings.hidesDockIcon)
                .help("Значок остаётся только в строке меню")
                .onChange(of: settings.hidesDockIcon) { _, hidden in Dock.apply(hidden: hidden) }
            Toggle("Запускать при входе в систему", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        note = "Автозапуск не изменился: \(error.localizedDescription)"
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
        }
    }

    private var panels: some View {
        let percent = Int((settings.panelScale * 100).rounded())
        return Section("Панели") {
            LabeledContent("Размер") {
                Slider(value: $settings.panelScale, in: Toolbar.scales).frame(width: 200)
                Text("\(percent)%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            PanelSample(scale: settings.panelScale).frame(maxWidth: .infinity).frame(height: 76)
        }
    }

    private var notifications: some View {
        Section("Уведомления") {
            LabeledContent {
                PlacePicker(place: $settings.toastPlace)
            } label: {
                Text("Где показывать")
                Text(settings.toastPlace.title)
            }
        }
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
}

/// Настоящая панель в натуральную величину, только без действий.
struct PanelSample: NSViewRepresentable {
    let scale: CGFloat

    final class Holder: NSView {
        let bar = Toolbar.sample()
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            bar.setFrameOrigin(CGPoint(x: ((bounds.width - bar.frame.width) / 2).rounded(),
                                       y: ((bounds.height - bar.frame.height) / 2).rounded()))
        }
    }

    func makeNSView(context: Context) -> Holder {
        let holder = Holder()
        holder.addSubview(holder.bar)
        return holder
    }

    func updateNSView(_ holder: Holder, context: Context) {
        holder.bar.resize(scale)
        holder.needsLayout = true
    }
}

/// Экран в миниатюре: точка — место уведомления. По клику пример переезжает туда.
struct PlacePicker: View {
    @Binding var place: Toast.Place
    private let size = CGSize(width: 208, height: 110)
    private let cell = CGSize(width: 52, height: 32)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            RoundedRectangle(cornerRadius: 10).strokeBorder(.tertiary)
            ForEach(Toast.Place.allCases, id: \.self) { p in
                Button {
                    place = p
                    Toast.showPreview()
                } label: {
                    Capsule()
                        .fill(p == place ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                        .frame(width: p == place ? 36 : 10, height: p == place ? 14 : 10)
                        .frame(width: cell.width, height: cell.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(p.title)
                .accessibilityLabel(p.title)
                .accessibilityAddTraits(p == place ? .isSelected : [])
                .position(x: 4 + cell.width / 2 + (size.width - cell.width - 8) * p.unit.x,
                          y: 4 + cell.height / 2 + (size.height - cell.height - 8) * p.unit.y)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
