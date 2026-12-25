import Foundation

public enum Clock {
    /// 65 -> "1:05", 3661 -> "1:01:01"
    public static func format(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(max(0, min(seconds, 359_999)))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    public static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return L("now", "agora") }
        if minutes < 60 { return L("\(minutes) min ago", "há \(minutes) min") }
        if minutes < 24 * 60 { return L("\(minutes / 60) h ago", "há \(minutes / 60) h") }
        return L("\(minutes / 1440) d ago", "há \(minutes / 1440) d")
    }
}

/// Counts to a wall-clock date, so time asleep still counts.
public struct Countdown: Equatable {
    public private(set) var end: Date?
    private var left: TimeInterval

    public init(duration: TimeInterval, now: Date) {
        left = duration
        end = now.addingTimeInterval(duration)
    }

    public var isRunning: Bool { end != nil }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, end?.timeIntervalSince(now) ?? left)
    }

    public mutating func pause(now: Date) {
        left = remaining(at: now)
        end = nil
    }

    public mutating func resume(now: Date) {
        guard end == nil else { return }
        end = now.addingTimeInterval(left)
    }
}

/// Where a song is, worked out from the last known position instead of by asking repeatedly.
public struct Playhead: Equatable {
    public var position: TimeInterval
    public var date: Date
    public var isPlaying: Bool
    public var duration: TimeInterval

    public init(position: TimeInterval, date: Date, isPlaying: Bool, duration: TimeInterval) {
        self.position = position
        self.date = date
        self.isPlaying = isPlaying
        self.duration = duration
    }

    public func current(at now: Date) -> TimeInterval {
        let value = isPlaying ? position + now.timeIntervalSince(date) : position
        return max(0, min(value, duration))
    }
}

/// The reply of the AppleScript that asks Spotify what is playing.
public struct SpotifyReply: Equatable {
    public var isPlaying: Bool
    public var id, title, artist: String
    public var duration, position: TimeInterval
    public var artwork: URL?

    public init?(_ text: String) {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 7 else { return nil }
        // AppleScript writes decimals the way the Mac's region does, so "12,5" in Portugal.
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        isPlaying = lines[0] == "playing"
        id = lines[1]
        title = lines[2]
        artist = lines[3]
        duration = number(lines[4]) / 1000
        position = number(lines[5])
        let url = URL(string: lines[6])
        artwork = url?.scheme == "https" ? url : nil
    }
}
