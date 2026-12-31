import AppKit
import Carbon.HIToolbox

/// Глобальные хоткеи через Carbon: не требуют доступа к «Универсальному доступу».
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    /// Второй параметр — момент нажатия.
    var handler: ((Action, Date) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private(set) var failed: Set<Action> = []
    /// Что система отдала и что сработает прямо сейчас.
    private(set) var active: [Action: HotKey] = [:]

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
            if status == noErr, let ref {
                refs.append(ref)
                active[action] = key
            } else {
                failed.insert(action)
            }
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        active = [:]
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
