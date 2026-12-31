import AppKit
import Carbon.HIToolbox

struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    init(keyCode: Int, modifiers: Int) {
        self.keyCode = UInt32(keyCode)
        self.modifiers = UInt32(modifiers)
    }

    init?(event: NSEvent) {
        var m = 0
        if event.modifierFlags.contains(.command) { m |= cmdKey }
        if event.modifierFlags.contains(.shift) { m |= shiftKey }
        if event.modifierFlags.contains(.option) { m |= optionKey }
        if event.modifierFlags.contains(.control) { m |= controlKey }
        let code = Int(event.keyCode)
        let isFunctionKey = Self.names[code]?.hasPrefix("F") == true && Self.names[code]!.count > 1
        // Без ⌘, ⌥ или ⌃ хоткей перехватывал бы обычный ввод.
        guard m & (cmdKey | optionKey | controlKey) != 0 || isFunctionKey,
              Self.names[code] != nil else { return nil }
        self.init(keyCode: code, modifiers: m)
    }

    var title: String {
        let m = Int(modifiers)
        return (m & controlKey != 0 ? "⌃" : "") + (m & optionKey != 0 ? "⌥" : "")
            + (m & shiftKey != 0 ? "⇧" : "") + (m & cmdKey != 0 ? "⌘" : "")
            + (Self.names[Int(keyCode)] ?? "?")
    }

    static let names: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
        kVK_ANSI_9: "9", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_Grave: "`",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
        kVK_ANSI_Backslash: "\\", kVK_Space: "Пробел",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
    ]
}

enum Action: String, CaseIterable, Identifiable {
    case area, screen, scroll, ocr, video, videoScreen

    var isVideo: Bool { self == .video || self == .videoScreen }
    var id: String { rawValue }

    var title: String {
        switch self {
        case .area: "Скриншот области"
        case .screen: "Скриншот всего экрана"
        case .scroll: "Скриншот с прокруткой"
        case .ocr: "Распознать текст"
        case .video: "Запись области"
        case .videoScreen: "Запись всего экрана"
        }
    }

    var symbol: String {
        switch self {
        case .area: "rectangle.dashed"
        case .screen: "display"
        case .scroll: "arrow.up.and.down.square"
        case .ocr: "text.viewfinder"
        case .video: "record.circle"
        case .videoScreen: "video"
        }
    }

    var defaultHotKey: HotKey {
        let key = switch self {
        case .area: kVK_ANSI_9
        case .screen: kVK_ANSI_0
        case .scroll: kVK_ANSI_7
        case .ocr: kVK_ANSI_8
        case .video, .videoScreen: kVK_ANSI_6
        }
        return HotKey(keyCode: key, modifiers: self == .videoScreen ? cmdKey | optionKey : cmdKey | shiftKey)
    }
}

/// Глобальные хоткеи через Carbon: не требуют доступа к «Универсальному доступу».
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    /// Второй параметр — момент нажатия.
    var handler: ((Action, Date) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private(set) var failed: Set<Action> = []

    func registerAll() {
        installHandler()
        unregisterAll()
        failed = []
        for (index, action) in Action.allCases.enumerated() {
            let key = Settings.shared.hotKey(for: action)
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x534E_4D4B, id: UInt32(index))
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.insert(action) }
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let actions = Action.allCases
            if Int(id.id) < actions.count {
                let action = actions[Int(id.id)]
                let pressed = Date(timeIntervalSinceNow: GetEventTime(event) - GetCurrentEventTime())
                HotKeyCenter.shared.handler?(action, pressed)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
