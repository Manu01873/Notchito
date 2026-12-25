import AppKit
import QuickLookThumbnailing
import SwiftUI
import NotchCore

/// Files the person parked in the notch. They are copies, which take no extra space on the
/// Mac's own disk, so removing one here never touches the original.
@MainActor
final class Shelf: ObservableObject {
    struct Item: Identifiable, Equatable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    @Published private(set) var isCopying = false
    @Published private(set) var problem: String?
    var isDragging = false
    var onDragEnd: () -> Void = {}

    private let folder = Paths.support.appendingPathComponent("shelf", isDirectory: true)

    init() {
        Paths.ensure(folder)
        reload()
    }

    func add(_ urls: [URL]) {
        isCopying = true
        problem = nil
        let folder = folder
        Task {
            let failed = await Task.detached(priority: .userInitiated) { () -> Int in
                urls.filter { url in
                    // One folder per file, so two files with the same name can coexist.
                    let slot = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    do {
                        try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: url, to: slot.appendingPathComponent(url.lastPathComponent))
                        return false
                    } catch {
                        try? FileManager.default.removeItem(at: slot)
                        return true
                    }
                }.count
            }.value
            isCopying = false
            if failed > 0 { problem = failed == 1
                    ? L("Couldn't keep 1 file.", "Não consegui guardar 1 ficheiro.")
                    : L("Couldn't keep \(failed) files.", "Não consegui guardar \(failed) ficheiros.") }
            reload()
        }
    }

    func remove(_ item: Item) {
        try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
        reload()
    }

    func clear() { items.forEach(remove) }

    private func reload() {
        let files = FileManager.default
        func created(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        }
        let slots = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        items = slots.sorted { created($0) > created($1) }.compactMap { slot in
            let content = try? files.contentsOfDirectory(at: slot, includingPropertiesForKeys: nil)
            return content?.first { $0.lastPathComponent != ".DS_Store" }.map { Item(url: $0) }
        }
        thumbnails = thumbnails.filter { entry in items.contains { $0.url == entry.key } }
    }

    func loadThumbnail(for item: Item) async {
        guard thumbnails[item.url] == nil else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: 86, height: 62), scale: 2, representationTypes: .all)
        let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        guard items.contains(item) else { return }
        thumbnails[item.url] = image ?? NSWorkspace.shared.icon(forFile: item.url.path)
    }
}

enum AirDrop {
    @MainActor
    static func send(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }
}

/// Lets a shelf file be dragged to any app. SwiftUI's own version hands over a promise
/// that some apps don't accept, and doesn't say when the drag ends.
struct FileDragArea: NSViewRepresentable {
    let url: URL
    let icon: NSImage?
    let shelf: Shelf

    func makeNSView(context: Context) -> FileDragView { FileDragView() }

    func updateNSView(_ view: FileDragView, context: Context) {
        view.url = url
        view.icon = icon
        view.shelf = shelf
        view.toolTip = url.lastPathComponent
    }
}

final class FileDragView: NSView, NSDraggingSource {
    var url: URL?
    var icon: NSImage?
    weak var shelf: Shelf?
    private var hasStarted = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { hasStarted = false }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2, let url { NSWorkspace.shared.open(url) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !hasStarted, let url else { return }
        hasStarted = true
        shelf?.isDragging = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let image = icon ?? NSWorkspace.shared.icon(forFile: url.path)
        let scale = min(bounds.width / max(image.size.width, 1), bounds.height / max(image.size.height, 1), 1)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        item.setDraggingFrame(
            NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height),
            contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { .copy }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        shelf?.isDragging = false
        shelf?.onDragEnd()
    }
}
