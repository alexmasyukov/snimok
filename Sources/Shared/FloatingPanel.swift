import AppKit

/// Прозрачная панель поверх всех окон и рабочих столов. Не отбирает активность у текущего приложения.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(frame: CGRect, content: NSView? = nil, clickThrough: Bool = false) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(frame, display: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = clickThrough
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let content { contentView = content }
    }
}
