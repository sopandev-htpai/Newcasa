import Foundation
import AppKit
import Combine

@MainActor
final class LibraryViewModel: ObservableObject {

    // MARK: - Published state

    @Published var rootFolders: [FolderNode] = []
    @Published var selectedFolder: FolderNode?
    @Published var photos: [PhotoItem] = []
    @Published var selectedPhoto: PhotoItem?
    @Published var selectedPhotos: Set<PhotoItem> = []
    @Published var isViewerOpen: Bool = false
    @Published var isScanning: Bool = false
    @Published var sortOrder: SortOrder = .nameAscending
    @Published var searchText: String = ""
    @Published var thumbnailSize: CGFloat = 240 {
        didSet { UserDefaults.standard.set(Double(thumbnailSize), forKey: thumbnailSizeKey) }
    }
    @Published var errorMessage: String?

    // MARK: - Types

    enum SortOrder: String, CaseIterable {
        case nameAscending    = "Name A→Z"
        case nameDescending   = "Name Z→A"
        case dateAscending    = "Date Oldest"
        case dateDescending   = "Date Newest"
        case sizeAscending    = "Size Smallest"
        case sizeDescending   = "Size Largest"
    }

    // MARK: - Persistence key

    private let bookmarksKey = "savedFolderBookmarks"
    private let thumbnailSizeKey = "thumbnailSize"

    // MARK: - Computed

    var displayedPhotos: [PhotoItem] {
        var items = photos
        if !searchText.isEmpty {
            items = items.filter {
                $0.filename.localizedCaseInsensitiveContains(searchText) ||
                $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(searchText) })
            }
        }
        return items.sorted(by: sortComparator)
    }

    private var sortComparator: (PhotoItem, PhotoItem) -> Bool {
        switch sortOrder {
        case .nameAscending:   return { $0.filename.localizedCompare($1.filename) == .orderedAscending }
        case .nameDescending:  return { $0.filename.localizedCompare($1.filename) == .orderedDescending }
        case .dateAscending:   return { $0.dateModified < $1.dateModified }
        case .dateDescending:  return { $0.dateModified > $1.dateModified }
        case .sizeAscending:   return { $0.fileSize < $1.fileSize }
        case .sizeDescending:  return { $0.fileSize > $1.fileSize }
        }
    }

    // MARK: - Init / persistence

    init() {
        if let saved = UserDefaults.standard.object(forKey: thumbnailSizeKey) as? Double {
            thumbnailSize = CGFloat(saved)
        }
        loadBookmarks()
    }

    // MARK: - Folder management

    /// Presents an NSOpenPanel and adds the chosen folder.
    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder containing your photos"
        panel.prompt = "Add Folder"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        // Avoid duplicates
        guard !rootFolders.contains(where: { $0.url == url }) else { return }

        let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )

        let node = FolderNode(url: url, bookmarkData: bookmark)
        rootFolders.append(node)
        saveBookmarks()

        // Make the very first folder active right away
        if rootFolders.count == 1 {
            selectFolder(node)
        }
        Task { await scanFolder(node) }
    }

    func removeFolder(_ node: FolderNode) {
        rootFolders.removeAll { $0.id == node.id }
        if selectedFolder?.id == node.id {
            selectedFolder = nil
            photos = []
        }
        saveBookmarks()
    }

    func selectFolder(_ node: FolderNode?) {
        selectedFolder = node
        selectedPhoto = nil
        selectedPhotos = []
        isViewerOpen = false
        guard let node else { photos = []; return }
        Task { await loadPhotos(from: node) }
    }

    // MARK: - Scanning

    func scanFolder(_ node: FolderNode) async {
        isScanning = true
        defer { isScanning = false }

        let urls = await Task.detached(priority: .userInitiated) {
            FileService.collectPhotos(in: node.url)
        }.value

        node.photoCount = urls.count

        // Build child folder nodes
        let subs = await Task.detached(priority: .userInitiated) {
            FileService.subfolders(of: node.url).map { FolderNode(url: $0) }
        }.value
        node.children = subs

        if selectedFolder?.id == node.id {
            await loadPhotos(from: node)
        }
    }

    private func loadPhotos(from node: FolderNode) async {
        isScanning = true
        defer { isScanning = false }

        let urls = await Task.detached(priority: .userInitiated) {
            FileService.collectPhotos(in: node.url)
        }.value

        let items = urls.map { PhotoItem(url: $0) }
        photos = items

        // Kick off metadata + tag loading
        for item in items {
            Task.detached(priority: .utility) {
                let tags = EXIFService.readTags(from: item.url)
                let caption = EXIFService.readCaption(from: item.url)
                await MainActor.run {
                    item.tags = tags
                    item.caption = caption
                }
            }
        }
    }

    // MARK: - Refresh

    /// Re-scans the selected folder (e.g. after an edited copy is saved)
    /// and refreshes sidebar photo counts. Selection is preserved by URL
    /// since PhotoItem instances are re-created.
    func refreshCurrentFolder() async {
        guard let node = selectedFolder else { return }
        let selectedURL = selectedPhoto?.url
        await loadPhotos(from: node)
        if let url = selectedURL {
            selectedPhoto = photos.first { $0.url == url }
        }
        selectedPhotos = []
        refreshCounts()
    }

    /// Recomputes the recursive photo count badge of every root folder.
    func refreshCounts() {
        for root in rootFolders {
            Task {
                let count = await Task.detached(priority: .utility) { [url = root.url] in
                    FileService.collectPhotos(in: url).count
                }.value
                root.photoCount = count
            }
        }
    }

    // MARK: - Selection helpers

    func selectPhoto(_ photo: PhotoItem?) {
        selectedPhoto = photo
    }

    func navigate(direction: Int) {
        let list = displayedPhotos
        guard let current = selectedPhoto,
              let idx = list.firstIndex(of: current) else { return }
        let next = idx + direction
        if next >= 0 && next < list.count {
            selectedPhoto = list[next]
        }
    }

    // MARK: - File operations

    func trashSelected() async {
        let toDelete = selectedPhotos.isEmpty ? Set([selectedPhoto].compactMap { $0 }) : selectedPhotos
        for photo in toDelete {
            do {
                try await FileService.trash(url: photo.url)
                photos.removeAll { $0.id == photo.id }
                if selectedPhoto?.id == photo.id { selectedPhoto = nil }
                selectedPhotos.remove(photo)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func rename(photo: PhotoItem, to newName: String) async {
        do {
            let newURL = try await FileService.rename(url: photo.url, to: newName)
            // Refresh item
            if let idx = photos.firstIndex(of: photo) {
                let updated = PhotoItem(url: newURL)
                photos[idx] = updated
                if selectedPhoto?.id == photo.id { selectedPhoto = updated }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func move(photo: PhotoItem, to folder: FolderNode) async {
        do {
            _ = try await FileService.move(url: photo.url, to: folder.url)
            photos.removeAll { $0.id == photo.id }
            if selectedPhoto?.id == photo.id { selectedPhoto = nil }
            refreshCounts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func copy(photo: PhotoItem, to folder: FolderNode) async {
        do {
            _ = try await FileService.copy(url: photo.url, to: folder.url)
            // If the copy landed in (or under) the folder on screen, show it
            if let selected = selectedFolder,
               folder.url.path.hasPrefix(selected.url.path) {
                await refreshCurrentFolder()
            } else {
                refreshCounts()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Tags

    func saveTags(for photo: PhotoItem) {
        Task.detached(priority: .utility) {
            EXIFService.writeTags(photo.tags, caption: photo.caption, to: photo.url)
        }
    }

    // MARK: - Bookmark persistence

    private func saveBookmarks() {
        let bookmarks = rootFolders.compactMap { $0.bookmarkData }
        UserDefaults.standard.set(bookmarks, forKey: bookmarksKey)
    }

    private func loadBookmarks() {
        guard let saved = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] else { return }
        for data in saved {
            guard let url = FolderNode.resolveBookmark(data) else { continue }
            _ = url.startAccessingSecurityScopedResource()
            let node = FolderNode(url: url, bookmarkData: data)
            rootFolders.append(node)
        }
        // Scan all restored folders
        for node in rootFolders {
            Task { await scanFolder(node) }
        }
        // Auto-select the first folder so the gallery isn't empty on launch
        if let first = rootFolders.first {
            selectFolder(first)
        }
    }
}
