import AppKit
import EventKit
import Observation

/// Timers, and reminders that iMutter keeps itself. They're saved, so they survive a restart.
@MainActor @Observable
final class Timers {
    static let shared = Timers()
    struct Item: Codable, Identifiable, Equatable {
        var id = UUID()
        var label: String
        var date: Date
        var isReminder = false
        var title: String { isReminder ? label : label.isEmpty ? "Timer" : label == "Alarm" ? label : label + " timer" }
    }

    private(set) var items: [Item] = []
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var ringing: Task<Void, Never>?
    @ObservationIgnored private var rungAt: Date?
    var hasRung: Bool { rungAt.map { Date().timeIntervalSince($0) < 90 } ?? false }
    private static let file = Paths.root.appending(path: "timers.json")

    func begin() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode([Item].self, from: data) { items = saved }
        wait()
    }

    @discardableResult
    func add(_ label: String, at date: Date, isReminder: Bool = false) -> Item {
        let item = Item(label: label, date: date, isReminder: isReminder)
        items.append(item)
        items.sort { $0.date < $1.date }
        changed()
        return item
    }

    func remove(_ id: UUID) { items.removeAll { $0.id == id }; changed() }

    /// Stops the ringing, or if nothing rings, the timers that are running.
    func stop() -> [Item] {
        if hasRung || ringing != nil { silence(); rungAt = nil; return [] }
        let gone = items.filter { !$0.isReminder }
        items.removeAll { !$0.isReminder }
        changed()
        return gone
    }
    func putBack(_ old: [Item]) { items = (items + old).sorted { $0.date < $1.date }; changed() }
    func silence() { ringing?.cancel(); ringing = nil }

    private func changed() {
        if items.isEmpty { try? FileManager.default.removeItem(at: Self.file) } else if let data = try? JSONEncoder().encode(items) { try? data.write(to: Self.file, options: .atomic) }
        wait()
    }

    private func wait() {
        waiting?.cancel()
        guard !items.isEmpty else { return }
        waiting = Task {
            while !Task.isCancelled, let next = items.first {
                // Looks at the clock often enough to be right after the Mac wakes up.
                let left = next.date.timeIntervalSinceNow
                if left > 0 { try? await Task.sleep(for: .seconds(min(left, 5))); continue }
                // Never over someone who's talking.
                if Dictation.shared.isActive || ringing != nil { try? await Task.sleep(for: .milliseconds(300)); continue }
                items.removeFirst()
                ring(next)
                return changed()
            }
        }
    }

    private func ring(_ item: Item) {
        rungAt = Date()
        let late = -item.date.timeIntervalSinceNow > 60
        Dictation.shared.say(item.isReminder ? item.label : late ? "Ended at \(item.date.formatted(date: .omitted, time: .shortened))." : "Time’s up!", title: item.isReminder ? "Reminder" : item.title, button: item.isReminder ? "Got it" : "Stop", stays: true) { self.silence(); self.rungAt = nil }
        ringing = Task {
            for _ in 0..<(item.isReminder ? 2 : 14) {
                if Task.isCancelled || Dictation.shared.isActive { break }
                Chime.ring()
                try? await Task.sleep(for: .seconds(2))
            }
            if !Task.isCancelled { ringing = nil }
        }
    }

    static func left(_ item: Item) -> String {
        let s = max(0, Int(item.date.timeIntervalSinceNow.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Puts reminders in Apple's Reminders, so they show up on every device. iMutter keeps them itself if that isn't allowed.
@MainActor
enum Reminders {
    private static let store = EKEventStore()

    static func add(_ about: String, at date: Date?, hasTime: Bool) async -> (result: Actions.Result, back: Actions.Back) {
        if about.isEmpty, date == nil { return (.failed("Say what to remind you about."), { true }) }
        let title = about.isEmpty ? "Reminder" : about, when = date.map { When.write($0, hasTime: hasTime) }
        if await isAllowed(), let list = store.defaultCalendarForNewReminders() {
            let new = EKReminder(eventStore: store)
            new.title = title
            new.calendar = list
            if let date {
                new.dueDateComponents = Calendar.current.dateComponents(hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: date)
                if hasTime { new.addAlarm(EKAlarm(absoluteDate: date)) }
            }
            if (try? store.save(new, commit: true)) != nil {
                let id = new.calendarItemIdentifier
                return (.answer(when ?? "Added to Reminders", title), {
                    guard let old = store.calendarItem(withIdentifier: id) as? EKReminder else { return true }
                    return (try? store.remove(old, commit: true)) != nil
                })
            }
        }
        guard let date else { return (.failed("Say when, like “at 5”, or allow Reminders in System Settings."), { true }) }
        // A day without a time: in the morning, or in an hour if that's already over.
        let moment = hasTime ? date : max(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date, Date().addingTimeInterval(3600))
        let item = Timers.shared.add(title, at: moment, isReminder: true)
        return (.answer(When.write(moment), title), { Timers.shared.remove(item.id); return true })
    }

    static var isAsked: Bool { EKEventStore.authorizationStatus(for: .reminder) != .notDetermined }
    static var isOn: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    private static func isAllowed() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return true
        case .notDetermined: return (try? await store.requestFullAccessToReminders()) ?? false
        default: return false
        }
    }
}
