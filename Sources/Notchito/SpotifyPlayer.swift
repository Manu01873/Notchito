import AppKit
import NotchCore

/// Spotify announces every play, pause and song change, so nothing here asks repeatedly.
/// AppleScript is only used for the cover, the exact position and the buttons.
@MainActor
final class SpotifyPlayer: ObservableObject {
    nonisolated static let bundleID = "com.spotify.client"

    struct Track: Equatable {
        var id, title, artist: String
    }

    @Published private(set) var track: Track?
    @Published private(set) var playhead = Playhead(position: 0, date: .distantPast, isPlaying: false, duration: 0)
    @Published private(set) var cover: NSImage?
    @Published private(set) var tint = NSColor(white: 0.85, alpha: 1)
    /// Whether the closed notch shows the song. It stays for a few seconds after a pause.
    @Published private(set) var isVisible = false
    /// macOS refused access, so the person has to allow it in System Settings.
    @Published private(set) var isBlocked = false

    var isPlaying: Bool { playhead.isPlaying }
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) != nil }

    private let scripts = ScriptRunner()
    private var coverURL: URL?
    private var pendingHide: DispatchWorkItem?
    private var pendingRefresh: DispatchWorkItem?

    private var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            MainActor.assumeIsolated { self?.changed(info) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.bundleID else { return }
            MainActor.assumeIsolated { self?.clear() }
        }
        refresh()
    }

    private func changed(_ info: [AnyHashable: Any]) {
        let state = info["Player State"] as? String
        guard state != "Stopped", let title = info["Name"] as? String else {
            clear()
            return
        }
        let id = info["Track ID"] as? String ?? title
        func number(_ key: String) -> Double { (info[key] as? NSNumber)?.doubleValue ?? 0 }
        update(
            Track(id: id, title: title, artist: info["Artist"] as? String ?? ""),
            Playhead(
                position: number("Playback Position"), date: Date(),
                isPlaying: state == "Playing", duration: number("Duration") / 1000))

        // Several notices can arrive together when the song changes.
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    func refresh() {
        // Asking a closed Spotify would open it.
        guard isRunning else {
            clear()
            return
        }
        scripts.run(Self.stateScript) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let text):
                self.isBlocked = false
                guard let reply = SpotifyReply(text) else {
                    self.clear()
                    return
                }
                self.update(
                    Track(id: reply.id, title: reply.title, artist: reply.artist),
                    Playhead(
                        position: reply.position, date: Date(),
                        isPlaying: reply.isPlaying, duration: reply.duration))
                self.loadCover(reply.artwork)
            case .failure(let error):
                self.isBlocked = error.isNotAllowed
            }
        }
    }

    func playPause() { command("playpause") }
    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to position: TimeInterval) {
        let seconds = Int(max(0, min(position, playhead.duration)))
        playhead.position = TimeInterval(seconds)
        playhead.date = Date()
        command("set player position to \(seconds)")
    }

    func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func command(_ line: String) {
        guard isRunning else { return }
        scripts.run("tell application id \"\(Self.bundleID)\" to \(line)") { [weak self] result in
            if case .failure(let error) = result { self?.isBlocked = error.isNotAllowed }
        }
    }

    private func update(_ track: Track, _ playhead: Playhead) {
        if self.track != track { self.track = track }
        self.playhead = playhead

        pendingHide?.cancel()
        pendingHide = nil
        if playhead.isPlaying {
            if !isVisible { isVisible = true }
        } else if isVisible {
            let work = DispatchWorkItem { [weak self] in self?.isVisible = false }
            pendingHide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
        }
    }

    private func clear() {
        pendingHide?.cancel()
        pendingRefresh?.cancel()
        guard track != nil || isVisible else { return }
        track = nil
        cover = nil
        coverURL = nil
        isVisible = false
        playhead = Playhead(position: 0, date: Date(), isPlaying: false, duration: 0)
    }

    private func loadCover(_ url: URL?) {
        guard url != coverURL else { return }
        coverURL = url
        guard let url else {
            cover = nil
            return
        }
        Task { [weak self] in
            let data = try? await URLSession.shared.data(from: url).0
            let image = data.flatMap(NSImage.init(data:))
            guard let self, self.coverURL == url else { return }
            guard let image else {
                // Try again the next time the panel opens.
                self.coverURL = nil
                self.cover = nil
                return
            }
            self.cover = image
            self.tint = image.accent
        }
    }

    private static let stateScript = """
    with timeout of 3 seconds
        tell application id "\(bundleID)"
            set s to player state as string
            if s is "stopped" then return "stopped"
            set t to current track
            set art to ""
            try
                set art to artwork url of t
            end try
            return s & linefeed & (id of t) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (duration of t) & linefeed & (player position) & linefeed & art
        end tell
    end timeout
    """
}

struct ScriptError: Error {
    var number: Int
    /// errAEEventNotPermitted
    var isNotAllowed: Bool { number == -1743 }
}

/// Runs AppleScript away from the main thread, one at a time, so a slow Spotify can't freeze the notch.
final class ScriptRunner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "notchito.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]

    func run(_ source: String, then: @escaping @MainActor (Result<String, ScriptError>) -> Void) {
        queue.async {
            let result: Result<String, ScriptError> = autoreleasepool {
                let script = self.compiled[source] ?? NSAppleScript(source: source)
                // Seeking makes a new script each time, so only keep the fixed ones.
                if !source.contains("player position to") { self.compiled[source] = script }
                var error: NSDictionary?
                let value = script?.executeAndReturnError(&error)
                if let error {
                    return .failure(ScriptError(number: error[NSAppleScript.errorNumber] as? Int ?? 0))
                }
                return .success(value?.stringValue ?? "")
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { then(result) } }
        }
    }
}

extension NSImage {
    /// The average colour, brightened enough to read on black.
    var accent: NSColor {
        let fallback = NSColor(white: 0.85, alpha: 1)
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return fallback }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return fallback }
        let color = NSColor(
            srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1)
        return NSColor(
            hue: color.hueComponent, saturation: min(color.saturationComponent, 0.65),
            brightness: max(color.brightnessComponent, 0.85), alpha: 1)
    }
}
