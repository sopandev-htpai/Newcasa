import SwiftUI
import AppKit

/// The context-menu items shared by the gallery grid and the single-item
/// viewer. Rename and trash need host-owned UI state (sheet/confirmation),
/// so they are injected as callbacks; everything else acts directly.
struct MediaContextMenuItems: View {
    @ObservedObject var library: LibraryViewModel
    let photo: PhotoItem
    let onRename: () -> Void
    let onTrash: () -> Void

    var body: some View {
        Button("Open in Default App") {
            FileService.openWithDefaultApp(url: photo.url)
        }
        Button("Reveal in Finder") {
            FileService.revealInFinder(url: photo.url)
        }
        Divider()
        Button("Rename…", action: onRename)
        Menu("Move to…") {
            ForEach(library.rootFolders) { folder in
                Button(folder.name) {
                    Task { await library.move(photo: photo, to: folder) }
                }
            }
        }
        Menu("Copy to…") {
            ForEach(library.rootFolders) { folder in
                Button(folder.name) {
                    Task { await library.copy(photo: photo, to: folder) }
                }
            }
        }
        Divider()
        if !photo.isVideo {
            Menu("Export as PDF") {
                Button("Fit to Page") { Self.exportPDF(photo: photo, layout: .fitToPage, library: library) }
                Button("Original Size") { Self.exportPDF(photo: photo, layout: .originalSize, library: library) }
            }
            Divider()
        }
        Button("Move to Trash", role: .destructive, action: onTrash)
    }

    /// Save-panel + background export, shared by every menu instance.
    @MainActor
    static func exportPDF(photo: PhotoItem, layout: FileService.PDFLayout, library: LibraryViewModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = photo.url.deletingPathExtension().lastPathComponent + ".pdf"
        panel.directoryURL = photo.url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        let sourceURL = photo.url
        Task.detached(priority: .userInitiated) {
            do {
                try FileService.exportPDF(urls: [sourceURL], to: dest, layout: layout)
            } catch {
                await MainActor.run { library.errorMessage = error.localizedDescription }
            }
        }
    }
}
