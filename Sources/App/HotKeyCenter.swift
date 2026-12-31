import AppKit
import Carbon.HIToolbox

/// Глобальные хоткеи через Carbon: не требуют доступа к «Универсальному доступу».
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    /// Второй параметр — момент нажатия.
    var handler: ((Action, Date) -> Void)?
    /// Что сработает прямо сейчас.
    private(set) var active: [Action: HotKey] = [:]
    /// Что система не отдала.
    private(set) var refused: [HotKey] = []
    private var refs: [EventHotKeyRef] = []
    private var isListening = false

    /// Включает сочетания из настроек вместо прежних.
    func registerAll() {
        listen()
        unregisterAll()
        for (index, action) in Action.allCases.enumerated() {
            let key = Settings.shared.hotKey(for: action)
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x534E_4D4B, id: UInt32(index))
            RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if let ref {
                refs.append(ref)
                active[action] = key
            } else {
                refused.append(key)
            }
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        (refs, active, refused) = ([], [:], [])
    }

    private func listen() {
        guard !isListening else { return }
        isListening = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            if Action.allCases.indices.contains(Int(id.id)) {
                let pressed = Date(timeIntervalSinceNow: GetEventTime(event) - GetCurrentEventTime())
                HotKeyCenter.shared.handler?(Action.allCases[Int(id.id)], pressed)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
