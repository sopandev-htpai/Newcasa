import SwiftUI
import AVFoundation

struct MetadataView: View {
    @ObservedObject var photo: PhotoItem
    @ObservedObject var library: LibraryViewModel

    @State private var exifData: [String: String] = [:]
    @State private var isLoadingEXIF: Bool = true
    @State private var newTag: String = ""
    @State private var searchText: String = ""
    @Environment(\.dismiss) private var dismiss

    private var filteredEXIF: [(key: String, value: String)] {
        let pairs = exifData.map { (key: $0.key, value: $0.value) }
            .sorted { $0.key < $1.key }
        if searchText.isEmpty { return pairs }
        return pairs.filter {
            $0.key.localizedCaseInsensitiveContains(searchText) ||
            $0.value.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.filename)
                        .font(.headline)
                    Text(photo.formattedSize)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.return)
            }
            .padding(16)
            .background(.bar)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Tagging is IPTC write-back — photos only
                    if !photo.isVideo {
                        // Rating
                        sectionHeader("Rating")
                        StarRatingView(rating: Binding(
                            get: { photo.rating },
                            set: { photo.rating = $0 }
                        ))

                        // Caption
                        sectionHeader("Caption")
                        TextEditor(text: Binding(
                            get: { photo.caption },
                            set: { photo.caption = $0 }
                        ))
                        .font(.callout)
                        .frame(height: 60)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

                        // Tags
                        sectionHeader("Tags")
                        FlowTagView(tags: Binding(
                            get: { photo.tags },
                            set: { photo.tags = $0 }
                        ))
                        HStack {
                            TextField("Add tag…", text: $newTag)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addTag() }
                            Button("Add", action: addTag)
                                .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                        }

                        Button("Save Tags & Caption") {
                            library.saveTags(for: photo)
                        }
                        .buttonStyle(.borderedProminent)

                        Divider()
                    }

                    // EXIF
                    sectionHeader(photo.isVideo ? "Video Info" : "EXIF / Metadata")
                    TextField("Filter fields…", text: $searchText)
                        .textFieldStyle(.roundedBorder)

                    if isLoadingEXIF {
                        ProgressView("Reading metadata…")
                    } else {
                        ForEach(filteredEXIF, id: \.key) { pair in
                            HStack(alignment: .top) {
                                Text(pair.key)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 180, alignment: .leading)
                                Text(pair.value)
                                    .font(.caption)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 2)
                            Divider()
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 520, height: 620)
        .task {
            let url = photo.url
            if photo.isVideo {
                exifData = await Self.videoInfo(for: url)
            } else {
                exifData = await Task.detached(priority: .utility) {
                    EXIFService.readMetadata(from: url)
                }.value
            }
            isLoadingEXIF = false
        }
    }

    /// Basic AVAsset-derived facts for video files.
    private static func videoInfo(for url: URL) async -> [String: String] {
        var info: [String: String] = [:]
        let asset = AVURLAsset(url: url)

        if let duration = try? await asset.load(.duration).seconds, duration.isFinite {
            let mins = Int(duration) / 60
            let secs = Int(duration) % 60
            info["Duration"] = String(format: "%d:%02d", mins, secs)
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first {
            if let size = try? await track.load(.naturalSize) {
                info["Dimensions"] = "\(Int(size.width)) × \(Int(size.height))"
            }
            if let fps = try? await track.load(.nominalFrameRate), fps > 0 {
                info["Frame Rate"] = String(format: "%.0f fps", fps)
            }
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            if let created = attrs[.creationDate] as? Date {
                info["Created"] = formatter.string(from: created)
            }
            if let modified = attrs[.modificationDate] as? Date {
                info["Modified"] = formatter.string(from: modified)
            }
        }
        info["Path"] = url.path
        return info
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: .whitespaces)
        guard !tag.isEmpty, !photo.tags.contains(tag) else { return }
        photo.tags.append(tag)
        newTag = ""
    }
}

// MARK: - Star rating

struct StarRatingView: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: star <= rating ? "star.fill" : "star")
                    .foregroundStyle(star <= rating ? .yellow : .secondary)
                    .font(.title3)
                    .onTapGesture {
                        rating = rating == star ? 0 : star
                    }
            }
        }
    }
}

// MARK: - Flow tag view

struct FlowTagView: View {
    @Binding var tags: [String]

    var body: some View {
        if tags.isEmpty {
            Text("No tags")
                .font(.caption)
                .foregroundStyle(.tertiary)
        } else {
            // Simple wrapping layout using a custom layout or HStack with wrap
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Text(tag)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                        Button {
                            tags.removeAll { $0 == tag }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
