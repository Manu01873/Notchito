import AppKit

/// Notices files being dragged in other apps, so the notch can open before the pointer reaches
/// the top edge of the screen, where macOS opens Mission Control. Works only during a drag.
@MainActor
final class FileDragWatcher {
    var onMove: (NSPoint) -> Void = { _ in }
    var onEnd: () -> Void = {}

    private let pasteboard = NSPasteboard(name: .drag)
    private var monitors: [Any] = []
    private var changeAtRest = NSPasteboard(name: .drag).changeCount
    private var checkedChange: Int?
    private var hasFiles = false

    func start() {
        // Also on press: a drag out of the shelf changes the number without any event here,
        // and the next text selection would otherwise look like that drag.
        add(.leftMouseDown) { $0.rest() }
        add(.leftMouseDragged) { $0.dragged() }
        add(.leftMouseUp) { $0.ended() }
    }

    private func add(_ mask: NSEvent.EventTypeMask, _ action: @escaping @MainActor (FileDragWatcher) -> Void) {
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        if let monitor { monitors.append(monitor) }
    }

    private func rest() {
        changeAtRest = pasteboard.changeCount
        checkedChange = nil
        hasFiles = false
    }

    private func dragged() {
        // The number changes when a real drag starts, not when text is selected or a window is moved.
        let change = pasteboard.changeCount
        guard change != changeAtRest else { return }
        if change != checkedChange {
            checkedChange = change
            hasFiles = pasteboard.types?.contains(.fileURL) == true
        }
        if hasFiles { onMove(NSEvent.mouseLocation) }
    }

    private func ended() {
        let hadFiles = hasFiles
        rest()
        if hadFiles { onEnd() }
    }
}
