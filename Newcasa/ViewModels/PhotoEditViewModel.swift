import Foundation
import AppKit
import Combine
import ImageIO

@MainActor
final class PhotoEditViewModel: ObservableObject {

    // MARK: - State

    @Published var adjustments: EditAdjustments = .default
    @Published var previewImage: NSImage?
    @Published var originalImage: NSImage?
    @Published var isShowingOriginal: Bool = false
    @Published var isCropping: Bool = false
    @Published var isEditingText: Bool = false
    @Published var isPlacingText: Bool = false
    @Published var selectedOverlayID: UUID?
    @Published var isProcessing: Bool = false
    @Published var isSaving: Bool = false
    @Published var saveMessage: String?
    @Published var sourceDPI: CGFloat = 72   // from image metadata; 72 if absent

    private var currentPhoto: PhotoItem?
    private var debounceTask: Task<Void, Never>?

    /// Called after a successful save so the library can refresh its grid and counts.
    var onSaveCompleted: (() -> Void)?

    // MARK: - Load photo

    func load(photo: PhotoItem) {
        // Compare by URL: a library refresh re-creates PhotoItem instances
        // for the same files, and that must not wipe in-progress edits.
        guard photo.url != currentPhoto?.url else {
            currentPhoto = photo
            return
        }
        currentPhoto = photo
        adjustments = .default
        isCropping = false
        isEditingText = false
        isPlacingText = false
        selectedOverlayID = nil
        previewImage = nil
        originalImage = nil

        Task.detached(priority: .userInitiated) {
            let img = NSImage(contentsOf: photo.url)
            let dpi = Self.readDPI(from: photo.url)
            await MainActor.run {
                self.originalImage = img
                self.previewImage = img
                self.sourceDPI = dpi
            }
        }
    }

    private nonisolated static func readDPI(from url: URL) -> CGFloat {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let dpi = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue,
              dpi > 0
        else { return 72 }
        return CGFloat(dpi)
    }

    // MARK: - Apply adjustments (debounced)

    func adjustmentsDidChange() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)  // 80 ms debounce
            guard !Task.isCancelled else { return }
            await applyPreview()
        }
    }

    private func applyPreview() async {
        guard let src = originalImage else { return }
        isProcessing = true
        var adj = adjustments
        // While the crop UI is active, preview the full frame so the user
        // sees what they are cropping.
        if isCropping { adj.cropRect = nil }
        // While text editing is active, overlays render as live SwiftUI
        // views on the canvas instead of being baked into the preview.
        if isEditingText { adj.textOverlays = [] }

        let url = currentPhoto?.url
        let result = await Task.detached(priority: .userInitiated) {
            EditingService.applyAdjustments(adj, to: src, sourceURL: url)
        }.value

        previewImage = result ?? src
        isProcessing = false
    }

    // MARK: - Crop mode

    func beginCrop() {
        isCropping = true
        adjustmentsDidChange()
    }

    func cancelCrop() {
        isCropping = false
        adjustmentsDidChange()
    }

    /// Commits the crop chosen in the overlay. Pass nil to clear the crop.
    func applyCrop(_ rect: CGRect?) {
        adjustments.cropRect = rect
        isCropping = false
        adjustmentsDidChange()
    }

    // MARK: - Text overlay mode

    func beginTextEditing() {
        isEditingText = true
        isPlacingText = adjustments.textOverlays.isEmpty
        adjustmentsDidChange()
    }

    func endTextEditing() {
        isEditingText = false
        isPlacingText = false
        selectedOverlayID = nil
        adjustments.textOverlays.removeAll {
            $0.text.trimmingCharacters(in: .whitespaces).isEmpty
        }
        adjustmentsDidChange()
    }

    /// Adds a new overlay at a normalised image position (from a canvas click).
    func placeText(at point: CGPoint) {
        var overlay = TextOverlay()
        overlay.position = point
        adjustments.textOverlays.append(overlay)
        selectedOverlayID = overlay.id
        isPlacingText = false
    }

    func deleteOverlay(id: UUID) {
        adjustments.textOverlays.removeAll { $0.id == id }
        if selectedOverlayID == id { selectedOverlayID = nil }
    }

    // MARK: - Resize

    /// Pixel size of the image after crop but before resize — the
    /// baseline the resize fields are prepopulated from.
    var effectiveBasePixelSize: CGSize? {
        guard let img = originalImage,
              let rep = img.representations.first,
              rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
        var w = CGFloat(rep.pixelsWide)
        var h = CGFloat(rep.pixelsHigh)
        if let crop = adjustments.cropRect {
            w = (w * crop.width).rounded()
            h = (h * crop.height).rounded()
        }
        return CGSize(width: w, height: h)
    }

    /// Sets the output size; passing nil (or the unchanged base size) clears it.
    func applyResize(_ size: CGSize?) {
        if let size, let base = effectiveBasePixelSize,
           abs(size.width - base.width) < 0.5, abs(size.height - base.height) < 0.5 {
            adjustments.targetPixelSize = nil
        } else {
            adjustments.targetPixelSize = size
        }
        adjustmentsDidChange()
    }

    // MARK: - Reset

    func reset() {
        adjustments = .default
        previewImage = originalImage
    }

    // MARK: - Save

    func saveAs(overwrite: Bool) async {
        guard let img = previewImage, let photo = currentPhoto else { return }
        isSaving = true
        defer { isSaving = false }

        // Copies always land next to the original (auto-incremented name).
        let result = await Task.detached(priority: .userInitiated) {
            EditingService.save(editedImage: img, originalURL: photo.url, overwrite: overwrite)
        }.value

        switch result {
        case .success(let saved):
            saveMessage = overwrite ? "Original overwritten" : "Saved \(saved.lastPathComponent)"
            if overwrite {
                // File content changed under the same URL — drop stale caches
                await ThumbnailService.shared.invalidate(url: photo.url)
                EditingService.invalidateAutoEnhance(for: photo.url)
            }
            onSaveCompleted?()
        case .failure(let err):
            saveMessage = "Error: \(err.localizedDescription)"
        }

        // Clear message after delay
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            saveMessage = nil
        }
    }

    var displayImage: NSImage? {
        isShowingOriginal ? originalImage : previewImage
    }
}
