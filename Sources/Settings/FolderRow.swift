import AppKit
import SwiftUI

/// Строка с папкой, по клику выбирается другая.
struct FolderRow: View {
    @Binding var folder: URL

    var body: some View {
        LabeledContent("Папка") {
            Button(FileManager.default.displayName(atPath: folder.path)) { choose() }.help(folder.path)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        if panel.runModal() == .OK, let url = panel.url { folder = url }
    }
}
