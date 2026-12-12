import Foundation
import AppKit

/// Wraps file-system operations: rename, move, copy, trash.
struct FileService {

    enum FileServiceError: LocalizedError {
        case destinationExists(URL)
        case cannotMove(Error)
        case cannotRename(Error)

        var errorDescription: String? {
            switch self {
            case .destinationExists(let url):  return "A file already exists at \(url.lastPathComponent)"
            case .cannotMove(let e):           return "Could not move: \(e.localizedDescription)"
            case .cannotRename(let e):         return "Could not rename: \(e.localizedDescription)"
            }
        }
    }

    // MARK: - Operations

    /// Moves a file to the Trash (recoverable).
    @MainActor
    static func trash(url: URL) async throws {
        try await Task.detached {
            var trashedURL: NSURL? = nil
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashedURL)
        }.value
    }

    /// Renames a file in-place.
    /// Returns the new URL on success.
    @MainActor
    static func rename(url: URL, to newName: String) async throws -> URL {
        let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        if FileManager.default.fileExists(atPath: newURL.path) {
            throw FileServiceError.destinationExists(newURL)
        }
        do {
            try FileManager.default.moveItem(at: url, to: newURL)
            return newURL
        } catch {
            throw FileServiceError.cannotRename(error)
        }
    }

    /// Moves a file to a target folder.
    /// Returns the new URL on success.
    @MainActor
    static func move(url: URL, to folder: URL) async throws -> URL {
        let destURL = folder.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: destURL.path) {
            throw FileServiceError.destinationExists(destURL)
        }
        do {
            try FileManager.default.moveItem(at: url, to: destURL)
            return destURL
        } catch {
            throw FileServiceError.cannotMove(error)
        }
    }

    /// Copies a file to a target folder.
    @MainActor
    static func copy(url: URL, to folder: URL) async throws -> URL {
        var destURL = folder.appendingPathComponent(url.lastPathComponent)
        // Auto-increment name if collision
        var counter = 1
        let base = url.deletingPathExtension().lastPathComponent
        let ext  = url.pathExtension
        while FileManager.default.fileExists(atPath: destURL.path) {
            destURL = folder.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        try FileManager.default.copyItem(at: url, to: destURL)
        return destURL
    }

    /// Opens the file's enclosing folder in Finder with the file selected.
    static func revealInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Opens the file with its default app.
    static func openWithDefaultApp(url: URL) {
        NSWorkspace.shared.open(url)
    }

    // MARK: - PDF export

    enum PDFLayout {
        case fitToPage      // image scaled to fill the page within margins
        case originalSize   // image at 1px = 1pt, anchored top-left (clipped if larger than the page)
    }

    /// Writes the given images into a multi-page PDF, one image per page.
    /// Pages are always A4 (orientation follows the image); more page
    /// sizes may be added later.
    static func exportPDF(urls: [URL], to dest: URL, layout: PDFLayout) throws {
        guard let ctx = CGContext(dest as CFURL, mediaBox: nil, nil) else {
            throw NSError(domain: "FileService", code: 10,
                          userInfo: [NSLocalizedDescriptionKey: "Could not create PDF at \(dest.lastPathComponent)"])
        }

        for url in urls {
            // Full-resolution load with EXIF orientation applied
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 20_000
            ]
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
            else { continue }

            // Physical size in points honours the image's DPI metadata —
            // 1pt = 1px would silently assume 72 DPI
            let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
            let dpi = (meta?[kCGImagePropertyDPIWidth] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 72
            let pxToPt = 72 / max(dpi, 1)
            let iw = CGFloat(img.width) * pxToPt
            let ih = CGFloat(img.height) * pxToPt

            // A4 page, oriented to match the image
            let portrait = ih >= iw
            let pw: CGFloat = portrait ? 595.2 : 841.8
            let ph: CGFloat = portrait ? 841.8 : 595.2
            let pageRect = CGRect(x: 0, y: 0, width: pw, height: ph)
            let drawRect: CGRect

            let margin: CGFloat = 24
            switch layout {
            case .fitToPage:
                let scale = min((pw - 2 * margin) / iw, (ph - 2 * margin) / ih)
                let w = iw * scale, h = ih * scale
                drawRect = CGRect(x: (pw - w) / 2, y: (ph - h) / 2, width: w, height: h)
            case .originalSize:
                // Top-left anchor (PDF origin is bottom-left, so place the
                // image's top edge a margin below the page's top edge)
                drawRect = CGRect(x: margin, y: ph - margin - ih, width: iw, height: ih)
            }

            var mediaBox = pageRect
            ctx.beginPage(mediaBox: &mediaBox)
            ctx.draw(img, in: drawRect)
            ctx.endPage()
        }

        ctx.closePDF()
    }

    // MARK: - Scanning

    /// Recursively collects all supported image URLs under a folder.
    static func collectPhotos(in folder: URL) -> [URL] {
        var results: [URL] = []
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            if kSupportedMediaExtensions.contains(url.pathExtension.lowercased()) {
                results.append(url)
            }
        }
        return results
    }

    /// Returns all immediate subfolder URLs within a given directory,
    /// sorted Finder-style (alphabetical, numeric-aware).
    static func subfolders(of folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        } ?? [])
        .sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}
