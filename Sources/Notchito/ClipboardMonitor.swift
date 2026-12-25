import AppKit
import NotchCore

/// macOS has no notice for "something was copied", so this compares one number each second.
/// It reads what was copied only when that number changes. Nothing is written to disk.
@MainActor
final class ClipboardMonitor: ObservableObject {
    @Published private(set) var history = ClipboardHistory()
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]
    /// macOS would ask on every copy, so wait until the person allows it for good.
    @Published private(set) var needsPermission = false

    private let pasteboard = NSPasteboard.general
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?

    func start() {
        resume()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
    }

    private func resume() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        checkPermission()
        if !needsPermission { read() }
    }

    func checkPermission() {
        var blocked = false
        if #available(macOS 15.4, *) {
            blocked = pasteboard.accessBehavior == .ask || pasteboard.accessBehavior == .alwaysDeny
        }
        if blocked != needsPermission { needsPermission = blocked }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") {
            NSWorkspace.shared.open(url)
        }
    }

    private func read() {
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: ClipboardHistory.privateTypes), let content = content() else { return }
        history.add(content, at: Date())
        if case .image(let data) = content, let entry = history.entries.first {
            thumbnails[entry.id] = Self.thumbnail(data)
        }
        dropUnusedThumbnails()
    }

    private func content() -> ClipboardEntry.Content? {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return .files(urls)
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            return text.utf8.count <= ClipboardHistory.maxTextLength ? ClipboardEntry.content(forText: text) : nil
        }
        if let png = pasteboard.data(forType: .png) {
            return png.count <= ClipboardHistory.maxImageBytes ? .image(png) : nil
        }
        // TIFF is what most apps offer, but it is uncompressed, so keep it as PNG.
        if let tiff = pasteboard.data(forType: .tiff),
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            return png.count <= ClipboardHistory.maxImageBytes ? .image(png) : nil
        }
        return nil
    }

    func copy(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        switch entry.content {
        case .text(let text), .link(let text): pasteboard.setString(text, forType: .string)
        case .files(let urls): pasteboard.writeObjects(urls as [NSURL])
        case .image(let data): pasteboard.setData(data, forType: .png)
        }
        lastChange = pasteboard.changeCount
    }

    func remove(_ entry: ClipboardEntry) {
        history.remove(entry.id)
        dropUnusedThumbnails()
    }

    func clear() {
        history.clear()
        dropUnusedThumbnails()
    }

    private func dropUnusedThumbnails() {
        let ids = Set(history.entries.map(\.id))
        thumbnails = thumbnails.filter { ids.contains($0.key) }
    }

    private static func thumbnail(_ data: Data) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 80,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }
}
