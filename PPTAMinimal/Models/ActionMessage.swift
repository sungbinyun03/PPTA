//
//  ActionMessage.swift
//  PPTAMinimal
//
//  Optional short note a user attaches to a lock or a snooze request.
//

import Foundation
import UserNotifications

enum ActionMessage {
    /// Client cap in `Character`s (grapheme clusters), so an emoji counts as 1 and is never cut mid-sequence.
    static let maxLength = 60

    /// Trims, collapses whitespace/newlines/control characters into single spaces, and caps at
    /// `maxLength`. Returns nil when nothing is left, so "empty" and "absent" behave the same.
    static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }

        var collapsed = ""
        var lastWasSpace = true // also drops leading whitespace
        for scalar in raw.unicodeScalars {
            // Not CharacterSet.controlCharacters: it includes format chars like ZWJ, which would split emoji sequences.
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar.properties.generalCategory == .control {
                if !lastWasSpace { collapsed.unicodeScalars.append(" ") }
                lastWasSpace = true
            } else {
                collapsed.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }

        let capped = String(collapsed.prefix(maxLength))
            .trimmingCharacters(in: .whitespaces) // the cut can leave a trailing space
        return capped.isEmpty ? nil : capped
    }

    /// A person's note as shown back to anyone: wrapped in curly quotes, so it reads as their voice
    /// rather than app copy. One definition for notifications and the lock / snooze tooltips.
    static func quoted(_ note: String) -> String { "\u{201C}\(note)\u{201D}" }

    /// Body of the local lock notification (titled with the coach's name): what they did, then their
    /// note when there is one, else the standing hint. Same copy as lockapp.py's alert.
    static func lockNotificationBody(message: String?) -> String {
        if let message = clean(message) { return "Locked your apps 🔒 \(quoted(message))" }
        return "Locked your apps 🔒 Head to a Peer's profile to ask for 10 more minutes."
    }

    /// Body of the local snooze notification (titled with the coach's name): what they did, then their
    /// note when there is one, else the standing grace-period line. Same copy as unlockapp.py's alert.
    static func snoozeNotificationBody(message: String?, minutes: Int) -> String {
        if let message = clean(message) { return "Gave you \(minutes) minutes ⏳ \(quoted(message))" }
        return "Gave you \(minutes) minutes ⏳ Make them count!"
    }

    /// Secondary line for the Home "Apps Locked" banner, or nil to keep the default copy.
    /// - Parameter coachFirstName: already reduced with `String.firstNameOnly` (not available to every
    ///   target that compiles this file).
    static func lockBannerText(coachFirstName: String, message: String?) -> String? {
        guard let message = clean(message) else { return nil }
        return "\(coachFirstName): \(message)"
    }

    /// The note a trainee attached to their snooze request to `coachUID`, read from the raw
    /// `userSettings/{trainee}` dictionary (these fields are deliberately not in the `UserSettings`
    /// Codable). Only while the coach is still in `snoozeRequestedCoachIds`, so a stale map entry
    /// never shows after the request is cleared.
    static func snoozeRequestMessage(from data: [String: Any], coachUID: String?) -> String? {
        guard let coachUID,
              let requested = data["snoozeRequestedCoachIds"] as? [String],
              requested.contains(coachUID),
              let messages = data["snoozeRequestMessages"] as? [String: Any] else { return nil }
        return clean(messages[coachUID] as? String)
    }

    /// Tooltip on the coach-side hand badge: the trainee's note in quotes, else the standing sentence.
    /// `firstName` is already reduced with `firstNameOnly`.
    static func snoozeRequestTooltip(firstName: String, note: String?) -> String {
        if let note { return quoted(note) }
        return "\(firstName) is asking for more time — open their profile to give them 10 minutes."
    }
}

// MARK: - Notes received today (on this phone)

/// Every note a Peer sent me today (with a lock, 10 more minutes, or an ask for more time), kept on
/// this phone in the shared App Group defaults so the notification service extension can record a
/// note while PPTA is closed. Shown on that Peer's profile, newest first; the badge tooltips on Home
/// show their latest. Pruned to the device's local day, so they clear at midnight.
///
/// Recorded from every place a note can reach the phone: the NSE (lock / extra-time pushes), the
/// app's push handlers, and the app's live listeners (my settings for lock and extra-time notes, each
/// Peer's settings for asks). The same note from the same Peer for the same action counts once a
/// day, so those sources don't double up. A note can still be missed if its push never arrives and
/// the command is replaced before the app next opens; a server log is future work. Compiled into the
/// app and the NSE.
enum ReceivedNotes {
    enum Kind: String, Codable {
        case lock, extraTime, askForTime

        /// Same emoji as the matching notification.
        var emoji: String {
            switch self {
            case .lock: return "🔒"
            case .extraTime: return "⏳"
            case .askForTime: return "🛐"
            }
        }
    }

    struct Entry: Codable, Equatable {
        let peerId: String
        let kind: Kind
        let note: String
        let at: Date

        /// How it reads on the Peer's profile: the action's emoji, then the note.
        var line: String { "\(kind.emoji) \(note)" }
    }

    /// Posted (in the process that recorded it) after a new note is saved, so open screens reload.
    static let didChange = Notification.Name("ReceivedNotes.didChange")

    private static let storageKey = "receivedNotes.today"

    /// The App Group shared with the NSE (same suite as ShieldSharedStore).
    static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: "group.com.sungbinyun.com.PPTADev") }

    /// Saves a note unless the same one from the same Peer for the same action is already there today.
    /// Drops anything from before today. Returns true if it was new.
    @discardableResult
    static func record(peerId: String, kind: Kind, note: String?, at: Date = Date(),
                       defaults: UserDefaults? = ReceivedNotes.sharedDefaults, now: Date = Date(),
                       calendar: Calendar = .current) -> Bool {
        guard let note = ActionMessage.clean(note), !peerId.isEmpty, let defaults,
              at >= calendar.startOfDay(for: now) else { return false }
        var entries = pruned(load(defaults), now: now, calendar: calendar)
        guard !entries.contains(where: { $0.peerId == peerId && $0.kind == kind && $0.note == note }) else { return false }
        entries.append(Entry(peerId: peerId, kind: kind, note: note, at: min(at, now)))
        save(entries, defaults)
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }

    /// Today's notes from this Peer, newest first.
    static func today(from peerId: String, defaults: UserDefaults? = ReceivedNotes.sharedDefaults,
                      now: Date = Date(), calendar: Calendar = .current) -> [Entry] {
        guard let defaults else { return [] }
        return pruned(load(defaults), now: now, calendar: calendar)
            .filter { $0.peerId == peerId }
            .sorted { $0.at > $1.at }
    }

    /// A lock or extra-time push (`type` lock / unlock, `by`, `message`, optional `at` in ms) or an ask
    /// for more time (`type: mercyRequest`, `uid`, `message`). Anything else, or no note, records nothing.
    static func record(fromPush payload: [AnyHashable: Any], defaults: UserDefaults? = ReceivedNotes.sharedDefaults) {
        guard let type = payload["type"] as? String, let note = payload["message"] as? String else { return }
        switch type {
        case "lock", "unlock":
            guard let by = payload["by"] as? String else { return }
            let at = (payload["at"] as? String).flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
            record(peerId: by, kind: type == "lock" ? .lock : .extraTime, note: note, at: at, defaults: defaults)
        case "mercyRequest":
            guard let uid = payload["uid"] as? String else { return }
            record(peerId: uid, kind: .askForTime, note: note, defaults: defaults)
        default:
            return
        }
    }

    static func pruned(_ entries: [Entry], now: Date, calendar: Calendar) -> [Entry] {
        let start = calendar.startOfDay(for: now)
        return entries.filter { $0.at >= start }
    }

    private static func load(_ defaults: UserDefaults) -> [Entry] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private static func save(_ entries: [Entry], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: storageKey) }
    }
}

// MARK: - Today's feed (on this phone)

/// Every notification this phone showed today (title and body, so a note in quotes comes with it),
/// newest first, for the Daily Feed on Home. A dismissed item stays hidden for the rest of the day. Kept in the App Group like `ReceivedNotes` and pruned
/// to the device's local day, so it clears at midnight.
///
/// Recorded wherever a notification passes through our code, keyed by its request identifier so
/// the sources never double up: the notification service extension (every server alert push carries
/// `mutable-content`, so this runs even with PPTA closed), the app's own local notifications
/// (`NotificationManager`, the DeviceActivity monitor), the app's foreground and tap handlers, and a
/// sweep of Notification Center when the app comes to the front. Nothing is recorded if
/// notifications are off for PPTA. Compiled into the app, the NSE and the monitor.
enum TodayFeed {
    struct Item: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let body: String
        let at: Date
    }

    /// Posted (in the process that recorded it) after a new item is saved.
    static let didChange = Notification.Name("TodayFeed.didChange")

    private static let storageKey = "todayFeed.items"
    /// Ids the user dismissed today, with when. Kept apart from the items so a Notification Center
    /// sweep can't bring a dismissed one back.
    private static let dismissedKey = "todayFeed.dismissed"
    /// Plenty for a day; the oldest drop off past this.
    static let maxItems = 150

    @discardableResult
    static func record(id: String, title: String, body: String, at: Date = Date(),
                       defaults: UserDefaults? = ReceivedNotes.sharedDefaults, now: Date = Date(),
                       calendar: Calendar = .current) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let defaults, !id.isEmpty, !(title.isEmpty && body.isEmpty),
              at >= calendar.startOfDay(for: now) else { return false }
        var items = pruned(load(defaults), now: now, calendar: calendar)
        guard !items.contains(where: { $0.id == id }),
              loadDismissed(defaults, now: now, calendar: calendar)[id] == nil else { return false }
        items.append(Item(id: id, title: title, body: body, at: min(at, now)))
        items.sort { $0.at > $1.at }
        save(Array(items.prefix(maxItems)), defaults)
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }

    /// A notification request, as the extension, the handlers or Notification Center hand it over.
    @discardableResult
    static func record(_ request: UNNotificationRequest, at: Date = Date(),
                       defaults: UserDefaults? = ReceivedNotes.sharedDefaults) -> Bool {
        record(id: request.identifier, title: request.content.title, body: request.content.body, at: at,
               defaults: defaults)
    }

    /// Today's items that weren't dismissed, newest first.
    static func items(defaults: UserDefaults? = ReceivedNotes.sharedDefaults, now: Date = Date(),
                      calendar: Calendar = .current) -> [Item] {
        guard let defaults else { return [] }
        let dismissed = loadDismissed(defaults, now: now, calendar: calendar)
        return pruned(load(defaults), now: now, calendar: calendar)
            .filter { dismissed[$0.id] == nil }
            .sorted { $0.at > $1.at }
    }

    /// Hides an item for the rest of the day (the small x on its row).
    static func dismiss(id: String, defaults: UserDefaults? = ReceivedNotes.sharedDefaults, now: Date = Date(),
                        calendar: Calendar = .current) {
        guard let defaults else { return }
        var dismissed = loadDismissed(defaults, now: now, calendar: calendar)
        dismissed[id] = now
        if let data = try? JSONEncoder().encode(dismissed) { defaults.set(data, forKey: dismissedKey) }
        save(pruned(load(defaults), now: now, calendar: calendar).filter { $0.id != id }, defaults)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    private static func loadDismissed(_ defaults: UserDefaults, now: Date, calendar: Calendar) -> [String: Date] {
        guard let data = defaults.data(forKey: dismissedKey),
              let all = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
        let start = calendar.startOfDay(for: now)
        return all.filter { $0.value >= start }
    }

    static func pruned(_ items: [Item], now: Date, calendar: Calendar) -> [Item] {
        let start = calendar.startOfDay(for: now)
        return items.filter { $0.at >= start }
    }

    private static func load(_ defaults: UserDefaults) -> [Item] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    private static func save(_ items: [Item], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: storageKey) }
    }
}
