import AppKit

/// Ввод надписей прямо на холсте.
extension Canvas: NSTextViewDelegate {
    func editText(_ index: Int) {
        let old = annotations[index]
        sketch.edit { $0.remove(at: index) }
        adoptStyle(of: old)
        beginText(at: old.points[0], text: old.text)
    }

    func beginText(at p: CGPoint, text: String) {
        let view = NSTextView(frame: CGRect(origin: p, size: CGSize(width: 40, height: 20)))
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.size = CGSize(width: 10000, height: 10000)
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.allowsUndo = true
        view.font = Annotation.font(width: lineWidth)
        view.textColor = color
        view.insertionPointColor = color
        view.string = text
        view.delegate = self
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.borderWidth = 1
        addSubview(view)
        editor = view
        fitEditor()
        window?.makeFirstResponder(view)
    }

    func textDidChange(_ notification: Notification) { fitEditor() }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        finishText()
        return true
    }

    func fitEditor() {
        guard let editor else { return }
        let a = Annotation(tool: .text, color: color, width: lineWidth, points: [editor.frame.origin],
                           text: editor.string.hasSuffix("\n") || editor.string.isEmpty ? editor.string + " " : editor.string)
        let size = a.bounds.size
        editor.setFrameSize(CGSize(width: size.width + 12, height: size.height))
    }

    func finishText() {
        guard let view = editor else { return }
        editor = nil
        let a = Annotation(tool: .text, color: color, width: lineWidth, points: [view.frame.origin], text: view.string)
        view.removeFromSuperview()
        if a.isMeaningful { sketch.edit { $0.append(a) } }
        window?.makeFirstResponder(self)
        stateChanged()
    }

    func discardText() {
        editor?.removeFromSuperview()
        editor = nil
    }
}
