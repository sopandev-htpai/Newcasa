import SwiftUI

/// Print-style crop aspect ratios (width : height).
private enum CropAspect: String, CaseIterable {
    case free = "Free Size"
    case r34  = "3:4"
    case r46  = "4:6"
    case r57  = "5:7"
    case r68  = "6:8"

    var ratio: CGFloat? {
        switch self {
        case .free: return nil
        case .r34:  return 3.0 / 4.0
        case .r46:  return 4.0 / 6.0
        case .r57:  return 5.0 / 7.0
        case .r68:  return 6.0 / 8.0
        }
    }
}

struct PhotoDetailView: View {
    @ObservedObject var library: LibraryViewModel
    @ObservedObject var editVM: PhotoEditViewModel
    @Binding var showEditPanel: Bool

    @StateObject private var videoVM = VideoPlayerController()

    @State private var showMetadata: Bool = false
    @State private var renameTarget: PhotoItem?
    @State private var renameText: String = ""
    @State private var showTrashConfirm: Bool = false
    @State private var cropDraft = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var cropAspect: CropAspect = .free
    @State private var textDragStart: CGPoint?
    @State private var zoom: CGFloat = 1.0
    @State private var dragOffset: CGSize = .zero
    @GestureState private var magnification: CGFloat = 1.0

    var body: some View {
        Group {
            if let photo = library.selectedPhoto {
                VStack(spacing: 0) {
                    if photo.isVideo {
                        videoCanvas
                            .contextMenu { viewerContextMenu(photo: photo) }
                    } else {
                        imageCanvas
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .top) { saveToast }
                            .animation(.easeOut(duration: 0.25), value: editVM.saveMessage)
                            .contextMenu {
                                // Suppressed while the crop / text overlays own the canvas
                                if !editVM.isCropping && !editVM.isEditingText {
                                    viewerContextMenu(photo: photo)
                                }
                            }
                    }

                    // Bottom strip: filename + nav
                    bottomBar(photo: photo)
                }
                .toolbar {
                    if photo.isVideo {
                        videoToolbarItems(photo: photo)
                    } else {
                        toolbarItems(photo: photo)
                    }
                }
                .onAppear { loadItem(photo) }
                .onChange(of: photo) { newPhoto in loadItem(newPhoto) }
                .onDisappear { videoVM.pause() }
                .onChange(of: editVM.isCropping) { active in
                    if active {
                        cropDraft = editVM.adjustments.cropRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                        cropAspect = .free
                    }
                }
            } else {
                noSelectionPlaceholder
            }
        }
        .sheet(isPresented: $showMetadata) {
            if let photo = library.selectedPhoto {
                MetadataView(photo: photo, library: library)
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
        .confirmationDialog(
            "Move photo to Trash?",
            isPresented: $showTrashConfirm,
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive) {
                Task { await library.trashSelected() }
            }
        }
    }

    @ViewBuilder
    private func viewerContextMenu(photo: PhotoItem) -> some View {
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

    // MARK: - Image canvas

    private var imageCanvas: some View {
        GeometryReader { geo in
            ZStack {
                Color(nsColor: .windowBackgroundColor)

                if editVM.isCropping {
                    cropCanvas(canvasSize: geo.size)
                } else if editVM.isEditingText {
                    textCanvas(canvasSize: geo.size)
                } else if let img = editVM.displayImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom * magnification)
                        .offset(dragOffset)
                        .gesture(dragGesture)
                        .gesture(magnifyGesture)
                        .onTapGesture(count: 2) {
                            withAnimation(.spring()) {
                                zoom = zoom == 1 ? 2 : 1
                                dragOffset = .zero
                            }
                        }
                } else {
                    ProgressView("Loading…")
                }

                // "Original" badge when holding compare button
                if editVM.isShowingOriginal {
                    VStack {
                        HStack {
                            Spacer()
                            Text("ORIGINAL")
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                                .padding(12)
                        }
                        Spacer()
                    }
                }

                if editVM.isProcessing {
                    VStack {
                        Spacer()
                        ProgressView()
                            .controlSize(.small)
                            .padding(.bottom, 8)
                    }
                }
            }
        }
    }

    // MARK: - Video

    private func loadItem(_ photo: PhotoItem) {
        if photo.isVideo {
            videoVM.load(url: photo.url)
        } else {
            videoVM.pause()
            editVM.load(photo: photo)
        }
    }

    private var videoCanvas: some View {
        VideoSurface(player: videoVM.player)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            // AVPlayerView consumes right-clicks itself (showing the system
            // frame-analysis menu); this layer keeps mouse events in SwiftUI
            // so our context menu applies.
            .overlay(Color.clear.contentShape(Rectangle()))
            .overlay(alignment: .top) { videoToast }
            .overlay(alignment: .bottom) { VideoScrubberBar(controller: videoVM) }
            .animation(.easeOut(duration: 0.25), value: videoVM.message)
    }

    @ViewBuilder
    private var videoToast: some View {
        if let message = videoVM.message {
            let isError = message.hasPrefix("Error")
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "camera.fill")
                    .foregroundStyle(isError ? .red : .green)
                Text(message)
                    .font(.callout.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
            .padding(.top, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ToolbarContentBuilder
    private func videoToolbarItems(photo: PhotoItem) -> some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                library.isViewerOpen = false
            } label: {
                Label("Back to Library", systemImage: "chevron.left")
                    .labelStyle(.titleAndIcon)
            }
            .help("Back to Library (Esc)")
            .keyboardShortcut(.cancelAction)
        }

        ToolbarItemGroup(placement: .automatic) {
            // Play / Pause
            Button {
                videoVM.togglePlayback()
            } label: {
                Image(systemName: videoVM.isPlaying ? "pause.fill" : "play.fill")
            }
            .help(videoVM.isPlaying ? "Pause (Space)" : "Play (Space)")
            .keyboardShortcut(.space, modifiers: [])

            // Take snapshot
            Button {
                videoVM.takeSnapshot()
            } label: {
                Image(systemName: "camera")
            }
            .help("Take Snapshot (S)")
            .keyboardShortcut("s", modifiers: [])

            // Snapshot destination
            Button {
                SnapshotLocation.choose()
            } label: {
                Image(systemName: "folder.badge.gearshape")
            }
            .help("Set Snapshot Location")

            Spacer()

            // Editing and compare don't apply to videos — kept visible but disabled
            Toggle(isOn: .constant(false)) {
                Label("Edit", systemImage: "slider.horizontal.3")
            }
            .toggleStyle(.button)
            .disabled(true)
            .help("Editing is not available for videos")

            Button {} label: {
                Image(systemName: "eye")
            }
            .disabled(true)
            .help("Compare is not available for videos")

            Toggle(isOn: $showMetadata) {
                Label("Info", systemImage: "info.circle")
            }
            .toggleStyle(.button)

            Button { FileService.revealInFinder(url: photo.url) } label: {
                Image(systemName: "folder")
            }
            .help("Reveal in Finder")
        }
    }

    // MARK: - Save toast

    @ViewBuilder
    private var saveToast: some View {
        if let message = editVM.saveMessage {
            let isError = message.hasPrefix("Error")
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isError ? .red : .green)
                Text(message)
                    .font(.callout.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
            .padding(.top, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Crop mode canvas

    @ViewBuilder
    private func cropCanvas(canvasSize: CGSize) -> some View {
        if let img = editVM.displayImage {
            // Inset the image so corner handles stay fully visible even
            // when the crop box sits on the image edges.
            let fit = fittedRect(for: img.size, in: canvasSize, padding: 28)
            ZStack(alignment: .topLeading) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: fit.width, height: fit.height)
                    .position(x: fit.midX, y: fit.midY)

                CropOverlayView(
                    canvasSize: canvasSize,
                    fitRect: fit,
                    crop: $cropDraft,
                    aspect: normalisedAspect(for: img.size)
                )
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 12) {
                    Picker("Aspect", selection: $cropAspect) {
                        ForEach(CropAspect.allCases, id: \.self) { a in
                            Text(a.rawValue).tag(a)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 150)

                    Button("Cancel") { editVM.cancelCrop() }

                    Button("Apply Crop") { commitCropDraft() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 16)
            }
            .onChange(of: cropAspect) { _ in
                snapDraftToAspect(imageSize: img.size)
            }
        } else {
            ProgressView("Loading…")
        }
    }

    /// Converts the selected pixel aspect (w:h) into normalised crop space,
    /// which is scaled by the image's own dimensions.
    private func normalisedAspect(for imageSize: NSSize) -> CGFloat? {
        guard let r = cropAspect.ratio, imageSize.width > 0, imageSize.height > 0 else { return nil }
        return r * imageSize.height / imageSize.width
    }

    /// Re-shapes the current draft to the selected ratio, keeping its centre.
    private func snapDraftToAspect(imageSize: NSSize) {
        guard let aspect = normalisedAspect(for: imageSize) else { return }
        let cx = cropDraft.midX, cy = cropDraft.midY
        var w = cropDraft.width
        var h = w / aspect
        if h > 1 { h = 1; w = aspect }
        if w > 1 { w = 1; h = 1 / aspect }
        let minX = min(max(0, cx - w / 2), 1 - w)
        let minY = min(max(0, cy - h / 2), 1 - h)
        cropDraft = CGRect(x: minX, y: minY, width: w, height: h)
    }

    // MARK: - Text overlay canvas

    @ViewBuilder
    private func textCanvas(canvasSize: CGSize) -> some View {
        if let img = editVM.displayImage {
            let fit = fittedRect(for: img.size, in: canvasSize)
            ZStack(alignment: .topLeading) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: fit.width, height: fit.height)
                    .position(x: fit.midX, y: fit.midY)
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                if editVM.isPlacingText {
                                    let p = CGPoint(
                                        x: min(max(0, (value.location.x - fit.minX) / fit.width), 1),
                                        y: min(max(0, (value.location.y - fit.minY) / fit.height), 1)
                                    )
                                    editVM.placeText(at: p)
                                } else {
                                    editVM.selectedOverlayID = nil
                                }
                            }
                    )

                ForEach(editVM.adjustments.textOverlays) { overlay in
                    overlayText(overlay, fit: fit)
                }
            }
            .overlay(alignment: .bottom) {
                Group {
                    if editVM.isPlacingText {
                        Text("Click on the image to place the text")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    } else {
                        Button("Done") { editVM.endTextEditing() }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                            .padding(10)
                    }
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 16)
            }
        } else {
            ProgressView("Loading…")
        }
    }

    private func overlayText(_ overlay: TextOverlay, fit: CGRect) -> some View {
        let fontSize = overlay.relativeSize * fit.height
        let isSelected = editVM.selectedOverlayID == overlay.id
        return Text(overlay.text.isEmpty ? " " : overlay.text)
            .font(Font(overlay.nsFont(size: fontSize) as CTFont))
            .foregroundColor(Color(nsColor: overlay.nsColor))
            .padding(4)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.white.opacity(0.25),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            )
            .position(
                x: fit.minX + overlay.position.x * fit.width,
                y: fit.minY + overlay.position.y * fit.height
            )
            .onTapGesture { editVM.selectedOverlayID = overlay.id }
            .gesture(overlayDragGesture(overlay, fit: fit))
    }

    private func overlayDragGesture(_ overlay: TextOverlay, fit: CGRect) -> some Gesture {
        DragGesture()
            .onChanged { v in
                if textDragStart == nil {
                    textDragStart = overlay.position
                    editVM.selectedOverlayID = overlay.id
                }
                guard let start = textDragStart,
                      let idx = editVM.adjustments.textOverlays.firstIndex(where: { $0.id == overlay.id })
                else { return }
                editVM.adjustments.textOverlays[idx].position = CGPoint(
                    x: min(max(0, start.x + v.translation.width / fit.width), 1),
                    y: min(max(0, start.y + v.translation.height / fit.height), 1)
                )
            }
            .onEnded { _ in textDragStart = nil }
    }

    private func commitCropDraft() {
        let isFullFrame = abs(cropDraft.minX) < 0.005 &&
                          abs(cropDraft.minY) < 0.005 &&
                          abs(cropDraft.width - 1) < 0.005 &&
                          abs(cropDraft.height - 1) < 0.005
        editVM.applyCrop(isFullFrame ? nil : cropDraft)
    }

    private func fittedRect(for imageSize: NSSize, in canvas: CGSize, padding: CGFloat = 0) -> CGRect {
        let available = CGSize(width: canvas.width - 2 * padding, height: canvas.height - 2 * padding)
        guard imageSize.width > 0, imageSize.height > 0,
              available.width > 0, available.height > 0 else { return .zero }
        let scale = min(available.width / imageSize.width, available.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (canvas.width - w) / 2, y: (canvas.height - h) / 2, width: w, height: h)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { v in dragOffset = v.translation }
            .onEnded { v in dragOffset = v.translation }
    }

    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .updating($magnification) { cur, state, _ in state = cur }
            .onEnded { val in
                zoom = max(0.5, min(8, zoom * val))
            }
    }

    // MARK: - Bottom bar

    private func bottomBar(photo: PhotoItem) -> some View {
        HStack(spacing: 16) {
            Button { library.navigate(direction: -1) } label: {
                Image(systemName: "chevron.left")
                    .imageScale(.large)
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(isFirst)

            Spacer()

            VStack(spacing: 3) {
                Text(photo.filename)
                    .font(.title3.weight(.medium))
                Text(photo.formattedSize)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button { library.navigate(direction: 1) } label: {
                Image(systemName: "chevron.right")
                    .imageScale(.large)
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(isLast)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.bar)
        .overlay(Divider(), alignment: .top)
        .disabled(editVM.isCropping || editVM.isEditingText)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func toolbarItems(photo: PhotoItem) -> some ToolbarContent {
        // Back to gallery
        ToolbarItem(placement: .navigation) {
            Button {
                library.isViewerOpen = false
            } label: {
                Label("Back to Library", systemImage: "chevron.left")
                    .labelStyle(.titleAndIcon)
            }
            .help("Back to Library (Esc)")
            .keyboardShortcut(.cancelAction)
        }

        ToolbarItemGroup(placement: .automatic) {
            // Full screen preview
            Button {
                FullScreenPreviewController.shared.present(library: library, editVM: editVM)
            } label: {
                Image(systemName: "play.fill")
            }
            .help("Full Screen Preview")
            .disabled(editVM.isCropping || editVM.isEditingText)

            // Zoom reset
            Button { withAnimation { zoom = 1; dragOffset = .zero } } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .help("Fit to window (⌘0)")

            Spacer()

            // Editing toggle
            Toggle(isOn: $showEditPanel) {
                Label("Edit", systemImage: "slider.horizontal.3")
            }
            .toggleStyle(.button)
            .help("Toggle Editing Panel (⌘E)")
            .keyboardShortcut("e", modifiers: .command)

            // Compare (view original) sits next to Edit — both act on the edit
            Button {
                editVM.isShowingOriginal.toggle()
            } label: {
                Image(systemName: editVM.isShowingOriginal ? "eye.fill" : "eye")
            }
            .help("Hold to compare with original")
            .disabled(editVM.adjustments.isDefault)

            // Metadata
            Toggle(isOn: $showMetadata) {
                Label("Info", systemImage: "info.circle")
            }
            .toggleStyle(.button)

            // Reveal in Finder
            Button { FileService.revealInFinder(url: photo.url) } label: {
                Image(systemName: "folder")
            }
            .help("Reveal in Finder")
        }
    }

    // MARK: - Helpers

    private var isFirst: Bool {
        guard let photo = library.selectedPhoto,
              let idx = library.displayedPhotos.firstIndex(of: photo) else { return true }
        return idx == 0
    }

    private var isLast: Bool {
        guard let photo = library.selectedPhoto,
              let idx = library.displayedPhotos.firstIndex(of: photo) else { return true }
        return idx == library.displayedPhotos.count - 1
    }

    private var noSelectionPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            Text("Select a photo")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
