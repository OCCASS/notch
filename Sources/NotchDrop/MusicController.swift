import AppKit
import Combine
import Foundation

@MainActor
final class MusicController: ObservableObject {
    @Published private(set) var title = "Nothing playing"
    @Published private(set) var artist = "Start music in any app"
    @Published private(set) var source = "SYSTEM PLAYER"
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var position: Double = 0
    @Published private(set) var artwork: NSImage?

    private var pollingTimer: Timer?
    private var progressTimer: Timer?
    private var requestInFlight = false
    private var reportedPosition: Double = 0
    private var reportedAt = Date()
    private var playbackRate: Double = 0
    private var currentBundleIdentifier: String?
    private var currentTrackIdentity: String?
    private var currentArtworkHash: Int?

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    func start() {
        refresh()
        pollingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.requestSnapshot() }
        }
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateProgressClock() }
        }
    }

    func stop() {
        pollingTimer?.invalidate()
        pollingTimer = nil
        progressTimer?.invalidate()
        progressTimer = nil
    }

    func refresh() {
        requestSnapshot()
    }

    func playPause() {
        if title != "Nothing playing" {
            isPlaying.toggle()
            playbackRate = isPlaying ? 1 : 0
            reportedPosition = position
            reportedAt = Date()
        }
        send(command: 2)
    }

    func previous() {
        send(command: 5)
    }

    func next() {
        send(command: 4)
    }

    private func requestSnapshot() {
        guard !requestInFlight else { return }
        requestInFlight = true

        Self.runSystemPlayer(arguments: ["snapshot"]) { [weak self] output in
            Task { @MainActor in
                guard let self else { return }
                self.requestInFlight = false
                self.apply(output: output)
            }
        }
    }

    private func send(command: Int) {
        Self.runSystemPlayer(arguments: ["command", String(command)]) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self?.refresh()
            }
        }
    }

    private func apply(output: Data?) {
        guard let output,
              let snapshot = try? JSONDecoder().decode(NowPlayingSnapshot.self, from: output),
              let snapshotTitle = snapshot.title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !snapshotTitle.isEmpty else {
            resetPlayer()
            return
        }

        title = snapshotTitle
        artist = snapshot.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? snapshot.album?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "Unknown artist"
        source = snapshot.source?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().nonEmpty
            ?? "SYSTEM PLAYER"
        duration = max(snapshot.duration ?? 0, 0)
        reportedPosition = min(
            max(snapshot.elapsedTime ?? 0, 0),
            duration > 0 ? duration : .greatestFiniteMagnitude
        )
        position = reportedPosition
        playbackRate = max(snapshot.playbackRate ?? 0, 0)
        isPlaying = playbackRate > 0.01
        reportedAt = Date()

        let trackIdentity = [snapshotTitle, snapshot.artist, snapshot.album]
            .compactMap { $0 }
            .joined(separator: "\u{1F}")
        let artworkHash = snapshot.artworkData?.hashValue

        if trackIdentity != currentTrackIdentity {
            currentTrackIdentity = trackIdentity
            currentBundleIdentifier = snapshot.bundleIdentifier
            currentArtworkHash = artworkHash
            artwork = decodedArtwork(snapshot.artworkData)
                ?? applicationIcon(bundleIdentifier: snapshot.bundleIdentifier)
        } else if let artworkHash,
                  artworkHash != currentArtworkHash,
                  let decoded = decodedArtwork(snapshot.artworkData) {
            currentArtworkHash = artworkHash
            artwork = decoded
        }
    }

    private func resetPlayer() {
        title = "Nothing playing"
        artist = "Start music in any app"
        source = "SYSTEM PLAYER"
        isPlaying = false
        duration = 0
        position = 0
        reportedPosition = 0
        playbackRate = 0
        currentBundleIdentifier = nil
        currentTrackIdentity = nil
        currentArtworkHash = nil
        artwork = nil
    }

    private func updateProgressClock() {
        guard playbackRate > 0.01 else { return }
        let elapsed = Date().timeIntervalSince(reportedAt) * playbackRate
        position = min(
            reportedPosition + elapsed,
            duration > 0 ? duration : .greatestFiniteMagnitude
        )
    }

    private func applicationIcon(bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier,
              let applicationURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleIdentifier
              ) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: applicationURL.path)
    }

    private func decodedArtwork(_ encoded: String?) -> NSImage? {
        guard let encoded,
              let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
              let image = NSImage(data: data) else {
            return nil
        }

        var proposedRect = NSRect(origin: .zero, size: image.size)
        guard let source = image.cgImage(
            forProposedRect: &proposedRect,
            context: nil,
            hints: nil
        ) else {
            return image
        }

        let side = min(source.width, source.height)
        let cropRect = CGRect(
            x: (source.width - side) / 2,
            y: (source.height - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = source.cropping(to: cropRect) else { return image }
        return NSImage(
            cgImage: cropped,
            size: NSSize(width: side, height: side)
        )
    }

    nonisolated private static func runSystemPlayer(
        arguments: [String],
        completion: @escaping (Data?) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async {
            guard let scriptURL = Bundle.main.url(
                forResource: "SystemNowPlaying",
                withExtension: "pl"
            ),
            let frameworksURL = Bundle.main.privateFrameworksURL else {
                completion(nil)
                return
            }
            let bridgeURL = frameworksURL.appendingPathComponent(
                "NotchDropMediaBridge.dylib"
            )

            let process = Process()
            let outputPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = [scriptURL.path, bridgeURL.path] + arguments
            process.standardOutput = outputPipe
            process.standardError = Pipe()

            do {
                try process.run()
                let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                completion(process.terminationStatus == 0 ? output : nil)
            } catch {
                completion(nil)
            }
        }
    }
}

private struct NowPlayingSnapshot: Decodable {
    let title: String?
    let artist: String?
    let album: String?
    let duration: Double?
    let elapsedTime: Double?
    let playbackRate: Double?
    let source: String?
    let bundleIdentifier: String?
    let artworkData: String?
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
