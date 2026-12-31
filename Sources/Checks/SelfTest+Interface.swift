import AppKit

/// Уведомления и панельки записи.
extension SelfTest {
    static func interface(_ out: URL) {
        toasts()
        recordPanels(out)
    }

    private static func toasts() {
        let area = CGRect(x: -300, y: 70, width: 1728, height: 1010), size = CGSize(width: 400, height: 90)
        let frames = Toast.Place.allCases.map { CGRect(origin: $0.origin(size, in: area), size: size) }
        check("уведомления внутри экрана в 8 разных местах", frames.allSatisfy(area.contains)
                && Set(frames.map { "\($0.origin)" }).count == 8)
        let top = Toast.Place.topLeft.origin(size, in: area), bottom = Toast.Place.bottomRight.origin(size, in: area)
        check("верх и низ не перепутаны", top == CGPoint(x: -276, y: 966) && bottom == CGPoint(x: 1004, y: 94), "\(top) \(bottom)")
        check("звуки скриншота на месте", Shutter.allCases.allSatisfy { ($0.sound != nil) == ($0 != .none) },
              Shutter.allCases.filter { $0.sound == nil }.map(\.rawValue).joined(separator: ", "))
    }

    private static func recordPanels(_ out: URL) {
        let screen = NSScreen.screens[0], area = CGRect(x: 200, y: 200, width: 1280, height: 720)
        func write(_ region: RegionPanels?, _ name: String) {
            region?.controls.contentView?.write(to: out.appendingPathComponent(name))
        }
        let hud = Recorder.panels(screen, nil) {}
        hud.status = "1:02:05"
        write(hud, "recording.png")
        hud.close()
        for (area, name) in [(area, "record-prompt.png"), (nil, "record-prompt-screen.png")] as [(CGRect?, String)] {
            var log: [String] = []
            let prompt = RecordPrompt(screen: screen, area: area, onStart: { log.append("старт") }, onCancel: { log.append("отмена") })
            write(prompt.region, name)
            let inside = prompt.region.map { screen.frame.contains($0.controls.frame) } ?? false
            let buttons = prompt.region?.controls.contentView?.all(NSButton.self) ?? []
            buttons.first { $0.title == "Начать запись" }?.performClick(nil)
            prompt.start() // второй раз начинать уже нечего
            check(area == nil ? "кнопка «Начать запись» для всего экрана" : "кнопка «Начать запись» для области",
                  inside && log == ["старт"] && prompt.region == nil && prompt.action == (area == nil ? .videoScreen : .video), "\(log)")
        }
    }
}
