import AppKit
import Carbon.HIToolbox

/// Клавиатура. Сочетания сверяются по кодам клавиш, поэтому работают в любой раскладке.
extension Canvas {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command), !flags.contains(.option), !flags.contains(.control) else { return false }
        let shift = flags.contains(.shift), code = Int(event.keyCode)
        if let editor, edit(editor, code, shift: shift) { return true }
        switch code {
        case kVK_ANSI_C where selection != nil: onCommand?(.copy)
        case kVK_ANSI_S where selection != nil: onCommand?(shift ? .saveAs : .save)
        case kVK_ANSI_Z: shift ? redo() : undo()
        case kVK_ANSI_A where mode == .edit: selectAllArea()
        case kVK_ANSI_W: onCommand?(.cancel)
        default: return false
        }
        return true
    }

    /// Своего меню «Правка» у приложения нет, поэтому правку текста передаём сами.
    private func edit(_ editor: NSTextView, _ code: Int, shift: Bool) -> Bool {
        switch code {
        case kVK_ANSI_V: editor.pasteAsPlainText(nil)
        case kVK_ANSI_X: editor.cut(nil)
        case kVK_ANSI_A: editor.selectAll(nil)
        case kVK_ANSI_Z: shift ? editor.undoManager?.redo() : editor.undoManager?.undo()
        case kVK_ANSI_C where editor.selectedRange().length > 0: editor.copy(nil)
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case kVK_Escape: onCommand?(.cancel)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if selection != nil, mode != .pick { onCommand?(.copy) }
        case kVK_Delete, kVK_ForwardDelete: deleteSelected()
        case kVK_LeftArrow: nudge(-step, 0)
        case kVK_RightArrow: nudge(step, 0)
        case kVK_UpArrow: nudge(0, -step)
        case kVK_DownArrow: nudge(0, step)
        default:
            if selection != nil, mode != .pick, let t = Tool.allCases.first(where: { $0.keyCode == event.keyCode }) {
                setTool(t)
            }
        }
    }
}
