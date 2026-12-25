import Foundation
import NotchCore

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    let ok = condition()
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}

let t0 = Date(timeIntervalSince1970: 1_000_000)
func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

Language.current = .english

// Time
check(Clock.format(65) == "1:05", "formats minutes")
check(Clock.format(3661) == "1:01:01", "formats hours")
check(Clock.format(.nan) == "0:00", "survives invalid values")
check(Clock.ago(t0, now: at(240)) == "4 min ago", "says how long ago")

var countdown = Countdown(duration: 60, now: t0)
check(countdown.remaining(at: at(20)) == 40, "timer counts")
countdown.pause(now: at(20))
check(countdown.remaining(at: at(500)) == 40, "paused timer stands still")
countdown.resume(now: at(500))
check(countdown.remaining(at: at(510)) == 30, "timer resumes")
check(countdown.remaining(at: at(9999)) == 0, "timer stops at zero")

// Spotify
let reply = SpotifyReply("playing\nid1\nNome\nArtista\n218000\n92,5\nhttps://i.scdn.co/image/x")
check(reply?.position == 92.5, "position with a decimal comma")
check(reply?.duration == 218, "duration in seconds")
check(SpotifyReply("stopped") == nil, "Spotify stopped")
let head = Playhead(position: 10, date: t0, isPlaying: true, duration: 100)
check(head.current(at: at(5)) == 15 && head.current(at: at(500)) == 100, "song position advances and stops at the end")

// Clipboard
var history = ClipboardHistory()
history.add(.text("a"), at: t0)
history.add(.text("b"), at: at(1))
history.add(.text("a"), at: at(2))
check(history.entries.map(\.title) == ["a", "b"], "repeats move to the top")
for i in 0..<80 { history.add(.text("n\(i)"), at: at(3)) }
check(history.entries.count == ClipboardHistory.limit, "history limit")
for i in 0..<20 { history.add(.image(Data([UInt8(i)])), at: at(4)) }
check(history.entries.filter { if case .image = $0.content { return true } else { return false } }.count == ClipboardHistory.imageLimit, "image limit")
check(ClipboardEntry.content(forText: "  \n") == nil, "ignores blank text")
check(ClipboardEntry.content(forText: "https://a.pt/x") == .link("https://a.pt/x"), "recognises links")
check(ClipboardEntry.content(forText: "https://a.pt and more") == .text("https://a.pt and more"), "text with a link is text")

Language.current = .portuguese
check(Clock.ago(t0, now: at(240)) == "há 4 min", "speaks Portuguese")
Language.current = .english

// Claude
var tracker = ClaudeTracker()
check(tracker.apply(.init(event: "UserPromptSubmit", sessionID: "s", cwd: "/x/notes"), now: t0) == nil, "Claude starts without an alert")
check(tracker.apply(.init(event: "PermissionRequest", sessionID: "s", cwd: "/x/notes", tool: "Bash"), now: at(1)) == .needsYou, "Claude says it needs you")
check(tracker.featured?.summary == "Wants to run a command in notes", "Claude summary")
tracker.apply(.init(event: "PostToolUse", sessionID: "s", tool: "Read"), now: at(2))
check(tracker.featured?.needsYou == true, "another tool keeps the alert")
tracker.apply(.init(event: "PostToolUse", sessionID: "s", tool: "Bash"), now: at(3))
check(tracker.featured?.phase == .working, "the same tool clears the alert")
check(tracker.apply(.init(event: "Stop", sessionID: "s"), now: at(4)) == .done, "Claude finishes")
tracker.apply(.init(event: "PostToolUse", sessionID: "s", tool: "Bash"), now: at(5))
check(tracker.featured?.phase == .done, "a late event does not reopen a session")
check(tracker.featured?.project == "notes", "keeps the folder name")
tracker.apply(.init(event: "UserPromptSubmit", sessionID: "z"), now: at(5 + ClaudeTracker.staleAfter))
check(tracker.sessions.count == 1, "forgets old sessions")

// Claude settings
let mine: [String: Any] = [
    "model": "opus",
    "hooks": ["Stop": [["hooks": [["type": "command", "command": "echo me"]]]]],
]
let path = "/Users/o'x/Application Support/\(ClaudeHooks.scriptName)"
let once = ClaudeHooks.install(in: mine, scriptPath: path)
let twice = ClaudeHooks.install(in: once, scriptPath: path)
check(ClaudeHooks.installed(in: once) && !ClaudeHooks.installed(in: mine), "connects to Claude")
check(NSDictionary(dictionary: once).isEqual(to: twice), "connecting twice adds nothing")
check(NSDictionary(dictionary: ClaudeHooks.uninstall(from: twice)).isEqual(to: mine), "disconnecting restores the settings")
check(ClaudeHooks.uninstall(from: ClaudeHooks.install(in: [:], scriptPath: path)).isEmpty, "leaves nothing behind")

// The real script
let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent("notchito check \(UUID().uuidString)")
let events = dir.appendingPathComponent("claude/events")
try fm.createDirectory(at: events, withIntermediateDirectories: true)
let script = dir.appendingPathComponent(ClaudeHooks.scriptName)
try ClaudeHooks.script.write(to: script, atomically: true, encoding: .utf8)

func runHook(_ event: String, _ json: String) throws -> (status: Int32, output: Data) {
    let process = Process(), input = Pipe(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [script.path, event]
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    input.fileHandleForWriting.write(Data(json.utf8))
    try input.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, data)
}
let payload = #"{"session_id":"abc","cwd":"/x/my \"best\" notes","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"secret \"session_id\":\"fake\""}}"#

let closed = try runHook("Stop", payload)
let leftovers = try fm.contentsOfDirectory(atPath: events.path)
check(closed.status == 0 && leftovers.isEmpty, "script writes nothing while the app is closed")
try "\(ProcessInfo.processInfo.processIdentifier)".write(to: dir.appendingPathComponent("claude/pid"), atomically: true, encoding: .utf8)
let open = try runHook("PermissionRequest", payload + String(repeating: " ", count: 200_000))
check(open.status == 0 && open.output.isEmpty, "script prints nothing")
let files = try fm.contentsOfDirectory(at: events, includingPropertiesForKeys: nil)
let written = try files.first.map { try Data(contentsOf: $0) } ?? Data()
check((try? JSONDecoder().decode(ClaudeEvent.self, from: written)) == ClaudeEvent(event: "PermissionRequest", sessionID: "abc", cwd: "/x/my \"best\" notes", tool: "Bash"), "script passes session, folder and tool")
check(!String(decoding: written, as: UTF8.self).contains("secret"), "script does not keep the command")
try fm.removeItem(at: dir)

print(failures == 0 ? "All good." : "\(failures) failed.")
exit(failures == 0 ? 0 : 1)
