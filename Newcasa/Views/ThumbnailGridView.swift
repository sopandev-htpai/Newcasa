import SwiftUI
import UniformTypeIdentifiers

struct ThumbnailGridView: View {
    @ObservedObject var library: LibraryViewModel

    @State private var renameTarget: PhotoItem?
    @State private var renameText: String = ""
    @State private var showTrashConfirm: Bool = false
    @State private var moveTarget: PhotoItem?
    @FocusState private var renameFocused: Bool

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: library.thumbnailSize, maximum: library.thumbnailSize + 40), spacing: 8)]
    }

    var body: some View {
        // The grid stays mounted even with no results — swapping it out for
        // the empty state would rebuild the toolbar and drop the search
        // field's focus mid-typing.
        grid
        .overlay {
            if library.isScanning && library.photos.isEmpty {
                ProgressView("Scanning…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if library.displayedPhotos.isEmpty {
                emptyState
            }
        }
        .toolbar { toolbarContent }
        .confirmationDialog(
            "Move \(library.selectedPhotos.count > 1 ? "\(library.selectedPhotos.count) photos" : "photo") to Trash?",
            isPresented: $showTrashConfirm,
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive) {
                Task { await library.trashSelected() }
            }
        }
        .sheet(item: $renameTarget) { photo in
            RenameSheet(
                originalName: photo.filename,
                newName: $renameText,
                onCommit: {
                    Task { await library.rename(photo: photo, to: renameText) }
                }
            )
        }
    }

    // MARK: - Grid

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(library.displayedPhotos) { photo in
                        ThumbnailCell(
                            photo: photo,
                            isSelected: library.selectedPhoto?.id == photo.id ||
                                        library.selectedPhotos.contains(photo),
                            thumbnailSize: library.thumbnailSize
                        )
                        .onTapGesture(count: 2) {
                            library.selectPhoto(photo)
                            library.isViewerOpen = true
                        }
                        .onTapGesture { library.selectPhoto(photo) }
                        .contextMenu {
                            MediaContextMenuItems(
                                library: library,
                                photo: photo,
                                onRename: {
                                    renameText = photo.filename
                                    renameTarget = photo
                                },
                                onTrash: {
                                    library.selectedPhotos = [photo]
                                    showTrashConfirm = true
                                }
                            )
                        }
                        .id(photo.id)
                    }
                }
                .padding(12)
            }
            .onAppear {
                // Coming back from the viewer: bring the selection into view
                if let selected = library.selectedPhoto {
                    proxy.scrollTo(selected.id, anchor: .center)
                }
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: library.searchText.isEmpty ? "photo.on.rectangle.angled" : "magnifyingglass")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            if !library.searchText.isEmpty {
                Text("No photos match “\(library.searchText)”")
                    .foregroundStyle(.secondary)
            } else if library.rootFolders.isEmpty {
                Text("Add a folder to get started")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Button {
                    library.addFolder()
                } label: {
                    Label("Add Folder…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if library.selectedFolder == nil {
                Text("Select a folder from the sidebar")
                    .foregroundStyle(.secondary)
            } else {
                Text("No photos found in this folder")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Toolbar

    // The toolbar keeps a fixed structure (visibility toggled via opacity/disabled,
    // never by inserting/removing items) so AppKit doesn't rebuild it mid-typing
    // and steal focus from the search field.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            ProgressView()
                .controlSize(.small)
                .opacity(library.isScanning ? 1 : 0)
        }

        // Fixed structure: the clear button toggles via opacity rather than
        // insertion so AppKit never rebuilds the toolbar mid-typing and
        // steals focus from the search field.
        ToolbarItemGroup(placement: .principal) {
            HStack(spacing: 4) {
                TextField("Search", text: $library.searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Button { library.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .opacity(library.searchText.isEmpty ? 0 : 1)
                .disabled(library.searchText.isEmpty)
            }
        }

        ToolbarItemGroup(placement: .automatic) {
            Picker("Sort", selection: $library.sortOrder) {
                ForEach(LibraryViewModel.SortOrder.allCases, id: \.self) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 140)

            Slider(value: $library.thumbnailSize, in: 80...360, step: 20)
                .frame(width: 80)
                .help("Thumbnail size")

            Button {
                if library.selectedPhotos.isEmpty, let photo = library.selectedPhoto {
                    library.selectedPhotos = [photo]
                }
                showTrashConfirm = true
            } label: {
                Image(systemName: "trash")
            }
            .help("Move selected to Trash")
            .disabled(library.selectedPhotos.isEmpty && library.selectedPhoto == nil)
        }
    }

}

// MARK: - Thumbnail cell

struct ThumbnailCell: View {
    @ObservedObject var photo: PhotoItem
    let isSelected: Bool
    let thumbnailSize: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
                    .frame(width: thumbnailSize, height: thumbnailSize)

                if let thumb = photo.thumbnail {
                    // Letterbox inside the fixed container — no crop, no stretch
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    if photo.isLoadingThumbnail {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        // Kick off async load
                        Color.clear.task(id: photo.url) {
                            photo.isLoadingThumbnail = true
                            let thumb = await ThumbnailService.shared.thumbnail(for: photo.url, size: thumbnailSize)
                            await MainActor.run {
                                photo.thumbnail = thumb
                                photo.isLoadingThumbnail = false
                            }
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
            )
            .overlay(alignment: .bottomLeading) {
                if photo.isVideo {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill")
                        Text("Video")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(6)
                }
            }

            Text(photo.filename)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: thumbnailSize)
        }
    }
}

// MARK: - Rename sheet

struct RenameSheet: View {
    let originalName: String
    @Binding var newName: String
    let onCommit: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("Rename File")
                .font(.headline)
            TextField("New name", text: $newName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
                .onSubmit { commit() }
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.escape)
                Spacer()
                Button("Rename") { commit() }
                    .keyboardShortcut(.return)
                    .disabled(newName.isEmpty || newName == originalName)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 380)
    }

    private func commit() {
        onCommit()
        dismiss()
    }
}
