import AppKit
import Combine
import SwiftUI
import NotchCore

final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        setAccessibilityLabel("Notch")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Without this, macOS pushes the window down to below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Watches the pointer and receives dragged files for the whole notch.
@MainActor
final class NotchContentView: NSView {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    /// Returns whether the drop would do something at that point.
    var onDrag: (_ point: NSPoint, _ isOwnFile: Bool) -> Bool = { _, _ in false }
    var onDragEnd: () -> Void = {}
    var onDrop: (_ urls: [URL]) -> Bool = { _ in false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let point = convert(sender.draggingLocation, from: nil)
        return onDrag(point, sender.draggingSource is FileDragView) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onDragEnd() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return !urls.isEmpty && onDrop(urls)
    }
}

@MainActor
final class NotchController {
    private let model = NotchModel()
    private let panel = NotchPanel()
    private let content = NotchContentView(frame: .zero)
    private let fileDrags = FileDragWatcher()
    private var cancellables = Set<AnyCancellable>()
    private var pendingHover: DispatchWorkItem?
    private var pendingShrink: DispatchWorkItem?
    private var pointerCheck: Timer?
    private var screenFrame = NSRect.zero

    private static let animation = Animation.spring(response: 0.34, dampingFraction: 0.86)
    private static let animationTime = 0.45

    func start() {
        let hosting = NotchHostingView(rootView: NotchRootView().environmentObject(model))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]
        content.addSubview(hosting)
        panel.contentView = content

        content.onEnter = { [weak self] in self?.pointerEntered() }
        content.onExit = { [weak self] in self?.pointerExited() }
        content.onDrag = { [weak self] in self?.dragMoved(to: $0, isOwnFile: $1) ?? false }
        content.onDragEnd = { [weak self] in self?.dragEnded() }
        content.onDrop = { [weak self] in self?.dropped($0) ?? false }

        fileDrags.onMove = { [weak self] in self?.fileDragMoved(to: $0) }
        fileDrags.onEnd = { [weak self] in self?.fileDragReleased() }

        model.close = { [weak self] in self?.setExpanded(false) }
        model.focus = { [weak self] in self?.panel.makeKey() }
        model.shelf.onDragEnd = { [weak self] in self?.scheduleCloseIfOutside() }

        // Any change of size goes through here, whatever caused it.
        model.objectWillChange
            .merge(with: model.claude.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.fitWindow() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateScreen() }
            .store(in: &cancellables)

        updateScreen()
        hosting.frame = content.bounds
        panel.orderFrontRegardless()

        fileDrags.start()
        model.spotify.start()
        model.claude.start()
        model.clipboard.start()
    }

    func stop() {
        model.claude.stop()
    }

    // MARK: Position

    private func updateScreen() {
        // The built-in display has the notch. Without one, draw a notch of the usual size.
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        guard let screen else { return }
        var metrics = Metrics()
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            metrics.notch = CGSize(
                width: screen.frame.width - left.width - right.width,
                height: screen.safeAreaInsets.top)
        }
        screenFrame = screen.frame
        model.metrics = metrics
        pendingShrink?.cancel()
        pendingShrink = nil
        panel.setFrame(frame(for: model.size), display: true)
    }

    private func frame(for size: CGSize) -> NSRect {
        let width = size.width + 2 * Metrics.ear
        // macOS keeps windows on whole points, but the real notch can start at half a point.
        // Growing evenly on both sides lets the centred drawing land exactly on it.
        return NSRect(
            x: screenFrame.midX - width / 2, y: screenFrame.maxY - size.height,
            width: width, height: size.height).integral
    }

    /// The window is never larger than what is drawn, except during an animation, so that
    /// it doesn't take clicks meant for the app below. It grows first and shrinks last.
    private func fitWindow() {
        let target = frame(for: model.size)
        pendingShrink?.cancel()
        pendingShrink = nil
        guard target != panel.frame else { return }

        let room = target.union(panel.frame)
        if room != panel.frame { panel.setFrame(room, display: true) }
        guard room != target else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingShrink = nil
            self.panel.setFrame(self.frame(for: self.model.size), display: true)
            self.scheduleCloseIfOutside()
        }
        pendingShrink = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.animationTime, execute: work)
    }

    // MARK: Opening and closing

    private func setExpanded(_ expanded: Bool) {
        pendingHover?.cancel()
        pendingHover = nil
        guard model.expanded != expanded else { return }

        if expanded {
            model.clearNotice()
            model.spotify.refresh()
            model.reminders.refresh()
            let open = CGSize(width: Metrics.openWidth, height: model.openHeight)
            panel.setFrame(frame(for: open).union(panel.frame), display: true)
        } else {
            model.isTyping = false
            model.isReceiving = false
            model.dropZone = nil
            if panel.isKeyWindow { panel.resignKey() }
            if model.tab == .settings { model.tab = .home }
        }
        withAnimation(Self.animation) { model.expanded = expanded }
        watchPointer(expanded)
    }

    private var pointerIsInside: Bool {
        // The top row of pixels is outside the frame as far as `contains` is concerned.
        frame(for: model.size).insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    private var mustStayOpen: Bool {
        model.isTyping || model.isReceiving || model.shelf.isDragging
    }

    private func pointerEntered() {
        guard !model.expanded else {
            pendingHover?.cancel()
            pendingHover = nil
            return
        }
        after(0.12) { [weak self] in
            guard let self, self.pointerIsInside else { return }
            self.setExpanded(true)
        }
    }

    private func pointerExited() {
        if model.expanded {
            scheduleCloseIfOutside()
        } else {
            pendingHover?.cancel()
            pendingHover = nil
        }
    }

    private func scheduleCloseIfOutside() {
        guard model.expanded, !mustStayOpen, !pointerIsInside, pendingHover == nil else { return }
        after(0.25) { [weak self] in
            guard let self, !self.mustStayOpen, !self.pointerIsInside else { return }
            self.setExpanded(false)
        }
    }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        pendingHover?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingHover = nil
            action()
        }
        pendingHover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// macOS can skip the exit event when the window changes size under the pointer.
    /// This only runs while the panel is open.
    private func watchPointer(_ on: Bool) {
        pointerCheck?.invalidate()
        pointerCheck = nil
        guard on else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // In case the release of a dragged file was never announced.
                if self.model.isReceiving, NSEvent.pressedMouseButtons & 1 == 0 { self.fileDragReleased() }
                self.scheduleCloseIfOutside()
            }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        pointerCheck = timer
    }

    // MARK: Dragged files

    /// A file is being dragged in another app. Opening while it is still below the notch keeps
    /// the pointer away from the top edge of the screen, where macOS opens Mission Control.
    private func fileDragMoved(to point: NSPoint) {
        guard !model.shelf.isDragging else { return }
        let zone = NSRect(x: screenFrame.midX - 210, y: screenFrame.maxY - 130, width: 420, height: 132)
        if zone.contains(point) {
            guard !model.isReceiving else { return }
            model.isReceiving = true
            setExpanded(true)
        } else if model.isReceiving, !pointerIsInside {
            dragEnded()
        }
    }

    /// A drop on the notch clears `isReceiving` by itself. This covers a file released elsewhere.
    private func fileDragReleased() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.model.isReceiving, NSEvent.pressedMouseButtons & 1 == 0 else { return }
            self.dragEnded()
        }
    }

    private func dragMoved(to point: NSPoint, isOwnFile: Bool) -> Bool {
        pendingHover?.cancel()
        pendingHover = nil
        if isOwnFile {
            // A shelf file can only go to the AirDrop box at the right.
            let zone: DropZone? = point.x > content.bounds.width * 0.66 ? .airDrop : nil
            if model.dropZone != zone { model.dropZone = zone }
            return zone != nil
        }
        if !model.isReceiving { model.isReceiving = true }
        setExpanded(true)
        let zone: DropZone = point.x > content.bounds.midX ? .airDrop : .keep
        if model.dropZone != zone { model.dropZone = zone }
        return true
    }

    private func dragEnded() {
        model.dropZone = nil
        model.isReceiving = false
        scheduleCloseIfOutside()
    }

    private func dropped(_ urls: [URL]) -> Bool {
        let zone = model.dropZone
        model.dropZone = nil
        model.isReceiving = false
        switch zone {
        case .airDrop:
            setExpanded(false)
            // Let the drag finish before another window opens.
            DispatchQueue.main.async { AirDrop.send(urls) }
            return true
        case .keep:
            model.tab = .files
            model.shelf.add(urls)
            return true
        case nil:
            return false
        }
    }
}
