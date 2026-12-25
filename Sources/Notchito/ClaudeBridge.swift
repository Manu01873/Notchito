import AppKit
import NotchCore

/// Claude Code's hooks leave a small file per event, and macOS says when the folder changes.
@MainActor
final class ClaudeBridge: ObservableObject {
    static let bundleID = "com.anthropic.claudefordesktop"

    @Published private var tracker = ClaudeTracker()
    @Published private(set) var isConnected = false
    @Published private(set) var problem: String?

    var onAlert: (ClaudeTracker.Alert) -> Void = { _ in }
    var featured: ClaudeSession? { tracker.featured }

    private let folder = Paths.support.appendingPathComponent("claude", isDirectory: true)
    private let scriptURL = Paths.support.appendingPathComponent(ClaudeHooks.scriptName)
    private var events: URL { folder.appendingPathComponent("events", isDirectory: true) }
    private var pidFile: URL { folder.appendingPathComponent("pid") }
    private var watcher: DispatchSourceFileSystemObject?

    /// Follows a link, so that a settings file kept elsewhere isn't replaced by a copy.
    private var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()
    }

    func start() {
        Paths.ensure(events)
        // Whatever arrived while the app was closed is old news.
        for file in pendingFiles() { try? FileManager.default.removeItem(at: file) }
        watch()
        try? "\(ProcessInfo.processInfo.processIdentifier)"
            .write(to: pidFile, atomically: true, encoding: .utf8)
        if let settings = try? readSettings(), ClaudeHooks.installed(in: settings) {
            isConnected = true
            try? writeScript()
        }
    }

    func stop() {
        watcher?.cancel()
        try? FileManager.default.removeItem(at: pidFile)
    }

    func open() {
        tracker.acknowledge()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    // MARK: Events

    private func watch() {
        let descriptor = Darwin.open(events.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readEvents() } }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        watcher = source
    }

    private func pendingFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: events, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return files.filter { $0.pathExtension == "json" }.sorted { date($0) < date($1) }
    }

    private func readEvents() {
        for file in pendingFiles() {
            let data = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
            guard let data, let event = try? JSONDecoder().decode(ClaudeEvent.self, from: data) else { continue }
            if let alert = tracker.apply(event, now: Date()) { onAlert(alert) }
        }
    }

    // MARK: Connecting

    func connect() {
        change { ClaudeHooks.install(in: $0, scriptPath: scriptURL.path) }
    }

    func disconnect() {
        change { ClaudeHooks.uninstall(from: $0) }
        if !isConnected { tracker = ClaudeTracker() }
    }

    private func change(_ edit: ([String: Any]) -> [String: Any]) {
        do {
            try writeScript()
            let settings = edit(try readSettings())
            try backUp()
            let data = try JSONSerialization.data(
                withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try FileManager.default.createDirectory(
                at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: settingsURL, options: .atomic)
            isConnected = ClaudeHooks.installed(in: settings)
            problem = nil
        } catch {
            problem = L("Couldn't change Claude's settings. They are as they were.", "Não consegui mudar as definições do Claude. Ficaram como estavam.")
        }
    }

    private struct UnreadableSettings: Error {}

    private func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        guard let settings = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw UnreadableSettings() }
        return settings
    }

    /// Keeps the file as it was before the first change this app made.
    private func backUp() throws {
        let backup = settingsURL.deletingLastPathComponent()
            .appendingPathComponent("settings.before-notchito.json")
        let files = FileManager.default
        guard files.fileExists(atPath: settingsURL.path), !files.fileExists(atPath: backup.path) else { return }
        try files.copyItem(at: settingsURL, to: backup)
    }

    private func writeScript() throws {
        Paths.ensure(Paths.support)
        try ClaudeHooks.script.write(to: scriptURL, atomically: true, encoding: .utf8)
    }
}
