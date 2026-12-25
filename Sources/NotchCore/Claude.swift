import Foundation

/// One line written by the hook script. It never carries prompts or tool input.
public struct ClaudeEvent: Decodable, Equatable {
    public var event: String
    public var sessionID: String
    public var cwd: String?
    public var tool: String?

    enum CodingKeys: String, CodingKey {
        case event, cwd
        case sessionID = "session_id"
        case tool = "tool_name"
    }

    public init(event: String, sessionID: String, cwd: String? = nil, tool: String? = nil) {
        self.event = event
        self.sessionID = sessionID
        self.cwd = cwd
        self.tool = tool
    }
}

public struct ClaudeSession: Equatable, Identifiable {
    public enum Phase: Equatable {
        case working
        case needsYou(tool: String?)
        case done
    }

    public let id: String
    public var project: String
    public var phase: Phase
    public var updated: Date

    public var needsYou: Bool {
        if case .needsYou = phase { return true }
        return false
    }

    public var summary: String {
        switch phase {
        case .working: return L("Working in \(project)", "A trabalhar em \(project)")
        case .done: return L("Finished in \(project)", "Acabou em \(project)")
        case .needsYou(let tool):
            switch tool {
            case "Bash": return L("Wants to run a command in \(project)", "Quer correr um comando em \(project)")
            case "Edit", "Write", "NotebookEdit": return L("Wants to change a file in \(project)", "Quer alterar um ficheiro em \(project)")
            case "AskUserQuestion": return L("Has a question in \(project)", "Tem uma pergunta em \(project)")
            case "ExitPlanMode": return L("Has a plan for you to review in \(project)", "Tem um plano para veres em \(project)")
            default: return L("Needs you in \(project)", "Precisa de ti em \(project)")
            }
        }
    }
}

public struct ClaudeTracker {
    public enum Alert: Equatable { case needsYou, done }

    public static let staleAfter: TimeInterval = 2 * 60 * 60

    public private(set) var sessions: [String: ClaudeSession] = [:]

    public init() {}

    @discardableResult
    public mutating func apply(_ event: ClaudeEvent, now: Date) -> Alert? {
        sessions = sessions.filter { now.timeIntervalSince($0.value.updated) < Self.staleAfter }
        guard !event.sessionID.isEmpty else { return nil }

        let current = sessions[event.sessionID]
        switch event.event {
        case "UserPromptSubmit":
            set(event, .working, now)
            return nil
        case "PermissionRequest":
            set(event, .needsYou(tool: event.tool), now)
            return .needsYou
        case "PostToolUse", "PostToolUseFailure":
            // These arrive in the background, so they may only end the wait for the same tool.
            guard case .needsYou(let pending)? = current?.phase, pending == event.tool else { return nil }
            set(event, .working, now)
            return nil
        case "Stop", "StopFailure":
            set(event, .done, now)
            return .done
        case "Interrupt", "SessionEnd":
            sessions[event.sessionID] = nil
            return nil
        default:
            return nil
        }
    }

    /// The person opened Claude, so nothing is waiting to be noticed any more.
    public mutating func acknowledge() {
        for (id, session) in sessions {
            switch session.phase {
            case .needsYou: sessions[id]?.phase = .working
            case .done: sessions[id] = nil
            case .working: break
            }
        }
    }

    /// The session worth showing: one that waits for the person, then one at work, then the last finished.
    public var featured: ClaudeSession? {
        func rank(_ session: ClaudeSession) -> Int {
            switch session.phase {
            case .needsYou: return 2
            case .working: return 1
            case .done: return 0
            }
        }
        return sessions.values.max {
            (rank($0), $0.updated, $0.id) < (rank($1), $1.updated, $1.id)
        }
    }

    private mutating func set(_ event: ClaudeEvent, _ phase: ClaudeSession.Phase, _ now: Date) {
        let folder = event.cwd.map { ($0 as NSString).lastPathComponent } ?? ""
        let project = folder.isEmpty ? (sessions[event.sessionID]?.project ?? "Claude") : folder
        sessions[event.sessionID] = ClaudeSession(
            id: event.sessionID, project: project, phase: phase, updated: now)
    }
}

/// Adds and removes this app's hooks in Claude Code's settings, leaving everything else as it was.
public enum ClaudeHooks {
    public static let scriptName = "notchito-claude-hook.sh"
    public static let events = [
        "UserPromptSubmit", "PermissionRequest", "PostToolUse", "PostToolUseFailure",
        "Stop", "StopFailure", "Interrupt", "SessionEnd",
    ]

    public static func installed(in settings: [String: Any]) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return events.allSatisfy { event in
            (hooks[event] as? [[String: Any]] ?? []).contains(where: isOurs)
        }
    }

    public static func install(in settings: [String: Any], scriptPath: String) -> [String: Any] {
        var result = uninstall(from: settings)
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        let quoted = "'" + scriptPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        for event in events {
            var hook: [String: Any] = [
                "type": "command",
                "command": "/bin/sh \(quoted) \(event)",
                "timeout": 5,
            ]
            if event.hasPrefix("PostToolUse") { hook["async"] = true }
            hooks[event] = (hooks[event] as? [Any] ?? []) + [["hooks": [hook]] as [String: Any]]
        }
        result["hooks"] = hooks
        return result
    }

    public static func uninstall(from settings: [String: Any]) -> [String: Any] {
        guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
        var result = settings
        for event in events {
            guard let groups = hooks[event] as? [[String: Any]] else { continue }
            let kept = groups.filter { !isOurs($0) }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        result["hooks"] = hooks.isEmpty ? nil : hooks
        return result
    }

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains {
            ($0["command"] as? String)?.contains(scriptName) == true
        }
    }

    /// Takes the event name as its argument and Claude's JSON on stdin. It keeps only the session,
    /// the folder and the tool name, prints nothing, and always succeeds, so it can't affect Claude.
    public static let script = #"""
    #!/bin/sh
    # Written by Notchito. Tells the notch when Claude is working, needs you or has finished.
    LC_ALL=C
    export LC_ALL
    umask 077
    dir="$(dirname "$0")/claude"
    input=$(head -c 65536)
    cat >/dev/null
    pid=$(cat "$dir/pid" 2>/dev/null)
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || exit 0
    field() {
        printf '%s' "$input" | tr '\n' ' ' | grep -oE "\"$1\" *: *\"([^\"\\\\]|\\\\.)*\"" | head -n 1
    }
    session=$(field session_id)
    [ -n "$session" ] || exit 0
    line="{\"event\":\"$1\",$session"
    for name in cwd tool_name; do
        value=$(field "$name")
        [ -n "$value" ] && line="$line,$value"
    done
    printf '%s}' "$line" >"$dir/$$.tmp" 2>/dev/null &&
        mv "$dir/$$.tmp" "$dir/events/$$-$1.json" 2>/dev/null
    exit 0

    """#
}
