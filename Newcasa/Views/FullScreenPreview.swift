import SwiftUI
import AppKit

/// Borderless full-screen image preview. Esc / Space / click closes,
/// arrow keys navigate the library.
@MainActor
final class FullScreenPreviewController {
    static let shared = FullScreenPreviewController()

    private var window: NSWindow?
    private var keyMonitor: Any?

    func present(library: LibraryViewModel, editVM: PhotoEditViewModel) {
        guard window == nil, let screen = NSScreen.main else { return }

        let win = KeyableBorderlessWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.level = .popUpMenu
        win.backgroundColor = .black
        win.isOpaque = true
        win.collectionBehavior = [.fullScreenAuxiliary, .stationary]
        win.contentView = NSHostingView(
            rootView: FullScreenPreviewContent(library: library, editVM: editVM) { [weak self] in
                self?.dismiss()
            }
        )
        win.makeKeyAndOrderFront(nil)
        NSCursor.setHiddenUntilMouseMoves(true)
        window = win

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window != nil else { return event }
            switch event.keyCode {
            case 53, 49:                    // Esc, Space
                self.dismiss()
                return nil
            case 123:                       // ←
                library.navigate(direction: -1)
                return nil
            case 124:                       // →
                library.navigate(direction: 1)
                return nil
            default:
                return event
            }
        }
    }

    func dismiss() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        window?.orderOut(nil)
        window = nil
    }
}

private final class KeyableBorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private struct FullScreenPreviewContent: View {
    @ObservedObject var library: LibraryViewModel
    @ObservedObject var editVM: PhotoEditViewModel
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black
            if let img = editVM.displayImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { close() }
    }
}
