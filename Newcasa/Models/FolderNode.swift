import Foundation

/// Node in the sidebar folder tree
final class FolderNode: Identifiable, ObservableObject {
    let id: UUID
    let url: URL
    var name: String { url.lastPathComponent }
    var path: String { url.path }

    @Published var children: [FolderNode] = []
    @Published var photoCount: Int = 0
    @Published var isExpanded: Bool = false

    /// Security-scoped bookmark data for re-access between launches
    var bookmarkData: Data?

    init(url: URL, bookmarkData: Data? = nil) {
        self.id = UUID()
        self.url = url
        self.bookmarkData = bookmarkData
    }

    /// Resolve a stored bookmark back to a live URL
    static func resolveBookmark(_ data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        return url
    }
}

extension FolderNode: Hashable {
    static func == (lhs: FolderNode, rhs: FolderNode) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
