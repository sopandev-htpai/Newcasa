import Foundation
import AppKit

/// Supported image file extensions
let kSupportedExtensions: Set<String> = [
    "jpg", "jpeg", "png", "heic", "heif", "tiff", "tif",
    "raw", "cr2", "cr3", "nef", "arw", "dng", "orf", "rw2",
    "gif", "bmp", "webp"
]

/// Video formats AVFoundation can reliably play
let kSupportedVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]

/// Everything the library scans for
let kSupportedMediaExtensions = kSupportedExtensions.union(kSupportedVideoExtensions)

/// Immutable identity + mutable state for one photo on disk
final class PhotoItem: Identifiable, ObservableObject {
    let id: UUID
    let url: URL
    let filename: String
    let fileExtension: String
    let fileSize: Int64
    let dateModified: Date
    let dateCreated: Date?

    @Published var thumbnail: NSImage?
    @Published var tags: [String] = []
    @Published var rating: Int = 0           // 0-5 stars
    @Published var caption: String = ""
    @Published var exifData: [String: String] = [:]
    @Published var isLoadingThumbnail: Bool = false

    var displayName: String { filename }

    var isVideo: Bool { kSupportedVideoExtensions.contains(fileExtension) }

    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSize)
    }

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.filename = url.lastPathComponent
        self.fileExtension = url.pathExtension.lowercased()

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.fileSize = attrs?[.size] as? Int64 ?? 0
        self.dateModified = attrs?[.modificationDate] as? Date ?? Date()
        self.dateCreated = attrs?[.creationDate] as? Date
    }
}

extension PhotoItem: Hashable {
    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
