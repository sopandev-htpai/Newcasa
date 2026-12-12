import SwiftUI
import AVKit
import AVFoundation

// MARK: - Snapshot location

/// Where video snapshots are written. Defaults to the real ~/Pictures
/// (granted by the sandbox Pictures entitlement); a user-chosen folder
/// is persisted as a security-scoped bookmark.
enum SnapshotLocation {
    private static let bookmarkKey = "snapshotLocationBookmark"

    static var current: URL {
        if let data = UserDefaults.standard.data(forKey: bookmarkKey) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                _ = url.startAccessingSecurityScopedResource()
                return url
            }
        }
        // Real home, not the sandbox container's
        let home = String(cString: getpwuid(getuid()).pointee.pw_dir)
        return URL(fileURLWithPath: home).appendingPathComponent("Pictures")
    }

    /// Folder chooser; the grant is persisted for future launches.
    @MainActor
    static func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = current
        panel.message = "Choose where video snapshots are saved"
        panel.prompt = "Set Snapshot Location"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        if let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        }
        _ = url.startAccessingSecurityScopedResource()
    }
}

// MARK: - Player controller

@MainActor
final class VideoPlayerController: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var message: String?

    /// Playhead position and total length, in seconds. Driven by a periodic
    /// observer while playing; `currentTime` is held steady while the user
    /// drags the scrubber so the thumb doesn't fight the playhead.
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isScrubbing: Bool = false

    let player = AVPlayer()
    private var currentURL: URL?
    private var endObserver: NSObjectProtocol?
    private var timeObserver: Any?

    init() {
        // ~10 updates/sec keeps the scrubber smooth without churn.
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: interval, queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.currentTime = time.seconds
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(url: URL) {
        guard url != currentURL else { return }
        currentURL = url
        pause()
        currentTime = 0
        duration = 0
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)

        // Duration isn't known synchronously; load it asynchronously.
        Task { [weak self] in
            guard let seconds = try? await item.asset.load(.duration).seconds,
                  seconds.isFinite else { return }
            await MainActor.run {
                guard self?.player.currentItem === item else { return }
                self?.duration = seconds
            }
        }

        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false }
        }
    }

    /// Moves the playhead to `seconds`, clamped to the video's length.
    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration))
        currentTime = clamped
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            // Replay from the start when the video has finished
            if let item = player.currentItem,
               item.duration.isNumeric,
               item.currentTime() >= item.duration {
                player.seek(to: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    /// Saves the frame at the current playhead as a JPEG in the
    /// snapshot location.
    func takeSnapshot() {
        guard let url = currentURL else { return }
        let time = player.currentTime()

        Task {
            do {
                let asset = AVURLAsset(url: url)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                let frame = try await generator.image(at: time).image

                let dir = SnapshotLocation.current
                let stamp: String = {
                    let f = DateFormatter()
                    f.dateFormat = "yyyyMMdd-HHmmss"
                    return f.string(from: Date())
                }()
                let base = url.deletingPathExtension().lastPathComponent
                let dest = dir.appendingPathComponent("\(base)-snapshot-\(stamp).jpg")

                let rep = NSBitmapImageRep(cgImage: frame)
                guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else {
                    throw NSError(domain: "Snapshot", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Could not encode snapshot"])
                }
                try data.write(to: dest)
                show("Snapshot saved to \(dir.lastPathComponent)")
            } catch {
                show("Error: \(error.localizedDescription)")
            }
        }
    }

    private func show(_ text: String) {
        message = text
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            message = nil
        }
    }
}

// MARK: - Player surface

/// AVPlayerView without built-in controls — playback is driven entirely
/// by the toolbar buttons and key bindings.
struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.showsFullScreenToggleButton = false
        if #available(macOS 14.0, *) {
            // Disables the system Copy/Share Subject & Image menu (VisionKit
            // frame analysis) — the app provides its own context menu.
            view.allowsVideoFrameAnalysis = false
        }
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

// MARK: - Scrubber

/// Formats a duration in seconds as `m:ss`, or `h:mm:ss` past an hour.
func formatTimecode(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%d:%02d", m, s)
}

/// Elapsed time, a draggable seek slider, and total duration. Driven by the
/// controller; dragging the slider scrubs the playhead live.
struct VideoScrubberBar: View {
    @ObservedObject var controller: VideoPlayerController

    var body: some View {
        HStack(spacing: 12) {
            Text(formatTimecode(controller.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 44, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { controller.currentTime },
                    set: { controller.seek(to: $0) }
                ),
                in: 0...max(controller.duration, 0.01),
                onEditingChanged: { editing in
                    controller.isScrubbing = editing
                }
            )

            Text(formatTimecode(controller.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 44, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.45), in: Capsule())
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .disabled(controller.duration <= 0)
    }
}
