import SwiftUI

@main
struct NewcasaApp: App {
    /// First-launch window size: nearly the full visible screen area
    /// (excludes menu bar and Dock). Only used when no saved window
    /// frame exists; afterwards macOS restores the user's last size.
    private static var initialWindowSize: CGSize {
        if let visible = NSScreen.main?.visibleFrame {
            return CGSize(width: visible.width * 0.94, height: visible.height)
        }
        return CGSize(width: 1440, height: 900)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: Self.initialWindowSize.width, height: Self.initialWindowSize.height)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {}   // Remove File > New
            CommandMenu("Photos") {
                Button("Add Folder…") {
                    // Forwarded via notification since we can't access @StateObject here
                    NotificationCenter.default.post(name: .addFolder, object: nil)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}

extension Notification.Name {
    static let addFolder = Notification.Name("newcasa.addFolder")
}
