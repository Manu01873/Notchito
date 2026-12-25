import AppKit
import EventKit
import NotchCore

/// Reads the Reminders app's own list. It loads only when the panel opens or the list changes.
@MainActor
final class RemindersStore: ObservableObject {
    struct Item: Identifiable, Equatable {
        var id: String
        var title: String
        var due: Date?
        var hasTime: Bool
        var isDone = false
    }

    enum Access { case unknown, allowed, denied }

    static let visible = 3

    @Published private(set) var items: [Item] = []
    @Published private(set) var access = Access.unknown
    @Published private(set) var problem: String?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    func refresh() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            access = .allowed
            observe()
            load()
        case .notDetermined:
            access = .unknown
        default:
            access = .denied
        }
    }

    func requestAccess() {
        guard access == .unknown else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        Task {
            _ = try? await store.requestFullAccessToReminders()
            refresh()
        }
    }

    func complete(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), !items[index].isDone,
              let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        items[index].isDone = true
        reminder.isCompleted = true
        save(reminder)
    }

    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        save(reminder)
    }

    func openApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func save(_ reminder: EKReminder) {
        do {
            try store.save(reminder, commit: true)
            problem = nil
        } catch {
            problem = L("Couldn't save.", "Não consegui guardar.")
        }
        // Leave the tick on screen for a moment before the reminder goes away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.load() }
    }

    private func observe() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.items.contains(where: \.isDone) else { return }
                self.load()
            }
        }
    }

    private func load() {
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = (reminders ?? []).map { reminder in
                Item(
                    id: reminder.calendarItemIdentifier, title: reminder.title ?? "",
                    due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                    hasTime: reminder.dueDateComponents?.hour != nil)
            }
            .sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.items = items } }
        }
    }
}

extension RemindersStore.Item {
    func dueText(now: Date = Date()) -> String? {
        guard let due else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        let locale = Language.locale
        let day: String
        switch days {
        case -1: day = L("Yesterday", "Ontem")
        case 0: day = L("Today", "Hoje")
        case 1: day = L("Tomorrow", "Amanhã")
        case 2...6: day = due.formatted(.dateTime.weekday(.wide).locale(locale)).capitalizedFirst
        default: day = due.formatted(.dateTime.day().month(.wide).locale(locale))
        }
        guard hasTime else { return day }
        return day + ", " + due.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(locale))
    }

    func isLate(now: Date = Date()) -> Bool {
        guard let due else { return false }
        return hasTime ? due < now : due < Calendar.current.startOfDay(for: now)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
