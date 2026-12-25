import SwiftUI
import NotchCore

/// The notch outline: it curves out of the top edge of the screen and rounds at the bottom.
struct NotchShape: Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let ear = Metrics.ear
        let (left, right) = (rect.minX + ear, rect.maxX - ear)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + ear), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - radius))
        path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: left + radius, y: rect.maxY), radius: radius)
        path.addLine(to: CGPoint(x: right - radius, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY - radius), radius: radius)
        path.addLine(to: CGPoint(x: right, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

enum Palette {
    static let dim = Color(white: 0.56)
    static let faint = Color(white: 0.14)
    static let card = Color(white: 0.085)
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let airDrop = Color(red: 0.04, green: 0.52, blue: 1)
}

struct NotchRootView: View {
    @EnvironmentObject private var model: NotchModel

    var body: some View { NotchBody(model: model, claude: model.claude) }
}

private struct NotchBody: View {
    @ObservedObject var model: NotchModel
    /// The open panel is taller while Claude has something to show.
    @ObservedObject var claude: ClaudeBridge

    var body: some View {
        let size = model.size
        let shape = NotchShape(radius: model.expanded ? 24 : 10)
        ZStack(alignment: .top) {
            shape.fill(.black)
            Group {
                if model.expanded {
                    OpenView(model: model)
                        .frame(width: Metrics.openWidth, height: model.openHeight, alignment: .top)
                        .transition(.opacity)
                } else {
                    ClosedView(model: model)
                        .frame(width: model.closedSize.width, height: model.closedSize.height, alignment: .top)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: size.width + 2 * Metrics.ear, height: size.height, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: size)
        .foregroundStyle(.white)
        .font(.system(size: 13))
        .environment(\.colorScheme, .dark)
        .environment(\.locale, Language.locale)
    }
}

// MARK: Closed

private struct ClosedView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading.frame(maxWidth: .infinity, alignment: .leading)
                trailing.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .frame(height: model.metrics.notch.height)
            if let text = model.closed.text {
                Text(text)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .frame(height: Metrics.textHeight - 6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var leading: some View {
        switch model.closed.leading {
        case .none: EmptyView()
        case .cover: CoverView(spotify: model.spotify, size: 22, radius: 5)
        case .claude: ClaudeMark(size: 16)
        case .timer: Image(systemName: "timer").font(.system(size: 14, weight: .medium))
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.closed.trailing {
        case .none: EmptyView()
        case .bars: ClosedBars(spotify: model.spotify)
        case .countdown: CountdownText(timer: model.timer).font(.system(size: 12.5, weight: .medium))
        }
    }
}

private struct ClosedBars: View {
    @ObservedObject var spotify: SpotifyPlayer

    var body: some View {
        SoundBars(color: spotify.tint, isPlaying: spotify.isPlaying)
            .frame(width: 21, height: 16)
            .accessibilityHidden(true)
    }
}

struct CoverView: View {
    @ObservedObject var spotify: SpotifyPlayer
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let cover = spotify.cover {
                Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack {
                    Palette.faint
                    Image(systemName: "music.note").font(.system(size: size * 0.42)).foregroundStyle(Palette.dim)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct CountdownText: View {
    @ObservedObject var timer: StudyTimer

    var body: some View {
        if let countdown = timer.countdown {
            if let end = countdown.end {
                // Ticks in step with the end, once a second and no more.
                TimelineView(.periodic(from: end.addingTimeInterval(-86_400), by: 1)) { context in
                    label(countdown.remaining(at: context.date).rounded())
                }
            } else {
                label(countdown.remaining(at: Date()).rounded()).opacity(0.5)
            }
        }
    }

    private func label(_ seconds: TimeInterval) -> some View {
        Text(Clock.format(seconds)).monospacedDigit().lineLimit(1).fixedSize()
    }
}

struct ClaudeMark: View {
    let size: CGFloat

    var body: some View {
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let length = canvas.width / 2 - 1
            for i in 0..<8 {
                let angle = Double(i) * .pi / 4
                var path = Path()
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
                context.stroke(path, with: .color(Palette.claude), style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Claude")
    }
}

/// Core Animation moves the bars in the system's own drawing process, at a low frame rate,
/// so the app does no work while music plays.
struct SoundBars: NSViewRepresentable {
    let color: NSColor
    let isPlaying: Bool

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.update(color: color, isPlaying: isPlaying) }

    final class BarsView: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        private static let heights: [CGFloat] = [8, 14, 10, 16, 9]
        private static let durations: [Double] = [0.62, 0.48, 0.71, 0.55, 0.66]
        private var isPlaying = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for bar in bars {
                bar.cornerRadius = 1.25
                layer?.addSublayer(bar)
            }
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: Self.heights[i])
                bar.position = CGPoint(x: 1.25 + CGFloat(i) * 4.5, y: bounds.midY)
            }
            CATransaction.commit()
        }

        // Layers lose their animations when they leave a window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { animate() }
        }

        func update(color: NSColor, isPlaying: Bool) {
            for bar in bars where bar.backgroundColor != color.cgColor { bar.backgroundColor = color.cgColor }
            guard isPlaying != self.isPlaying else { return }
            self.isPlaying = isPlaying
            animate()
        }

        private func animate() {
            let moves = isPlaying && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, bar) in bars.enumerated() {
                bar.removeAllAnimations()
                bar.transform = CATransform3DMakeScale(1, isPlaying ? 0.8 : 0.3, 1)
                guard moves else { continue }
                let animation = CABasicAnimation(keyPath: "transform.scale.y")
                animation.fromValue = 0.3
                animation.toValue = 1
                animation.duration = Self.durations[i]
                animation.autoreverses = true
                animation.repeatCount = .infinity
                animation.timeOffset = Double(i) * 0.23
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15)
                bar.add(animation, forKey: "bars")
            }
            CATransaction.commit()
        }
    }
}
