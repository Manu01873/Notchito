import AppKit
import Combine
import SwiftUI
import NotchCore

enum Tab: CaseIterable {
    case home, files, clipboard, timer, settings

    static let main: [Tab] = [.home, .files, .clipboard, .timer]

    var symbol: String {
        switch self {
        case .home: return "house"
        case .files: return "folder"
        case .clipboard: return "clipboard"
        case .timer: return "timer"
        case .settings: return "gearshape"
        }
    }

    var name: String {
        switch self {
        case .home: return L("Home", "Início")
        case .files: return L("Files", "Ficheiros")
        case .clipboard: return L("Clipboard history", "Histórico")
        case .timer: return L("Timer", "Temporizador")
        case .settings: return L("Settings", "Definições")
        }
    }
}

enum DropZone { case keep, airDrop }

struct Metrics: Equatable {
    var notch = CGSize(width: 185, height: 32)

    static let ear: CGFloat = 7
    static let openWidth: CGFloat = 560
    static let textHeight: CGFloat = 24
}

/// What the closed notch shows on each side and, for a moment, underneath.
struct ClosedLayout: Equatable {
    enum Leading { case none, cover, claude, timer }
    enum Trailing { case none, bars, countdown }

    var leading = Leading.none
    var trailing = Trailing.none
    var text: String?

    var wing: CGFloat {
        if text != nil || trailing == .countdown { return 57 }
        return leading == .none && trailing == .none ? 0 : 38
    }
}

@MainActor
final class NotchModel: ObservableObject {
    let spotify = SpotifyPlayer()
    let reminders = RemindersStore()
    let claude = ClaudeBridge()
    let shelf = Shelf()
    let clipboard = ClipboardMonitor()
    let timer = StudyTimer()

    @Published var metrics = Metrics()
    @Published var expanded = false
    @Published var tab = Tab.home
    @Published var closed = ClosedLayout()
    /// Files are being dragged in from another app.
    @Published var isReceiving = false
    @Published var dropZone: DropZone?
    /// Keeps the panel open while the person types.
    @Published var isTyping = false
    @Published private var notice: Notice?

    /// Set by the controller, which owns the window.
    var close: () -> Void = {}
    var focus: () -> Void = {}

    private struct Notice: Equatable {
        enum Kind { case claude, timer }
        var kind: Kind
        var text: String
        var id = UUID()
    }

    private var cancellables = Set<AnyCancellable>()

    init() {
        claude.onAlert = { [weak self] alert in
            switch alert {
            case .needsYou: self?.show(.claude, L("Claude needs you", "O Claude precisa de ti"), for: 10)
            case .done: self?.show(.claude, L("Claude has finished", "O Claude acabou"), for: 5)
            }
        }
        timer.onFinish = { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.show(.timer, L("Time's up", "Acabou o tempo"), for: 10)
        }
        Publishers.MergeMany(
            spotify.objectWillChange, claude.objectWillChange, timer.objectWillChange, objectWillChange
        )
        // The change is only readable after this turn of the run loop.
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.updateClosed() }
        .store(in: &cancellables)
    }

    var openHeight: CGFloat {
        let body: CGFloat
        if isReceiving {
            body = 118
        } else {
            switch tab {
            case .home: body = claude.featured == nil ? 162 : 214
            case .files: body = 122
            case .clipboard: body = 208
            case .timer: body = 104
            case .settings: body = 176
            }
        }
        return metrics.notch.height + 2 + body
    }

    var closedSize: CGSize {
        CGSize(
            width: metrics.notch.width + 2 * closed.wing,
            height: metrics.notch.height + (closed.text == nil ? 0 : Metrics.textHeight))
    }

    var size: CGSize {
        expanded ? CGSize(width: Metrics.openWidth, height: openHeight) : closedSize
    }

    func clearNotice() { notice = nil }

    private func show(_ kind: Notice.Kind, _ text: String, for seconds: Double) {
        let new = Notice(kind: kind, text: text)
        notice = new
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.notice == new { self?.notice = nil }
        }
    }

    private func updateClosed() {
        var layout = ClosedLayout()
        if spotify.isVisible {
            layout.leading = .cover
            layout.trailing = .bars
        }
        if timer.countdown != nil {
            if layout.leading == .none { layout.leading = .timer }
            layout.trailing = .countdown
        }
        if claude.featured?.needsYou == true { layout.leading = .claude }
        if let notice {
            layout.leading = notice.kind == .claude ? .claude : .timer
            layout.text = notice.text
        }
        if layout != closed { closed = layout }
    }
}
