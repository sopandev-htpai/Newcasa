import SwiftUI

struct ContentView: View {
    @StateObject private var library = LibraryViewModel()
    @StateObject private var editVM  = PhotoEditViewModel()

    @State private var showEditPanel: Bool = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Sidebar: folder tree (always retained)
            SidebarView(library: library)
        } detail: {
            // Gallery by default; full-view photo viewer after double-click
            if library.isViewerOpen, library.selectedPhoto != nil {
                HStack(spacing: 0) {
                    PhotoDetailView(library: library, editVM: editVM, showEditPanel: $showEditPanel)

                    if showEditPanel, library.selectedPhoto?.isVideo != true {
                        Divider()
                        EditingPanelView(editVM: editVM)
                    }
                }
            } else {
                ThumbnailGridView(library: library)
                    .frame(minWidth: 320)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            editVM.onSaveCompleted = { [weak library] in
                Task { await library?.refreshCurrentFolder() }
            }
        }
        .alert("Error", isPresented: Binding(
            get: { library.errorMessage != nil },
            set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK") { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }
}
