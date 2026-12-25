import Foundation
import NotchCore

@MainActor
final class StudyTimer: ObservableObject {
    static let presets = [5, 25, 50]

    @Published private(set) var countdown: Countdown?
    var onFinish: () -> Void = {}
    private var alarm: DispatchSourceTimer?

    func start(minutes: Int) {
        countdown = Countdown(duration: TimeInterval(minutes * 60), now: Date())
        setAlarm()
    }

    func togglePause() {
        guard var countdown else { return }
        if countdown.isRunning { countdown.pause(now: Date()) } else { countdown.resume(now: Date()) }
        self.countdown = countdown
        setAlarm()
    }

    func cancel() {
        countdown = nil
        setAlarm()
    }

    private func setAlarm() {
        alarm?.cancel()
        alarm = nil
        guard let countdown, countdown.isRunning else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        // Wall-clock time, so a Mac that slept through the end still says so on waking.
        source.schedule(wallDeadline: .now() + countdown.remaining(at: Date()))
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.cancel()
                self?.onFinish()
            }
        }
        source.resume()
        alarm = source
    }
}
