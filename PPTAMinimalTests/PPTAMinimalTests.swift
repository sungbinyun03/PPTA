//
//  PPTAMinimalTests.swift
//  PPTAMinimalTests
//
//  Created by Sungbin Yun on 1/12/25.
//

import Foundation
import Testing
@testable import PPTAMinimal
import UserNotifications

struct PPTAMinimalTests {

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

}

struct LockDecisionTests {

    private let t0 = Date(timeIntervalSince1970: 1_000)
    private let t1 = Date(timeIntervalSince1970: 2_000)

    private func verdict(
        pushId: String? = "A", pushUID: String? = "me", currentUID: String? = "me",
        latestId: String? = "A", latestAt: Date? = Date(timeIntervalSince1970: 1_000),
        before: String? = nil, now: String? = nil, newest: Date? = nil
    ) -> LockDecision.PushVerdict {
        LockDecision.pushVerdict(
            pushId: pushId, pushUID: pushUID, currentUID: currentUID,
            latestId: latestId, latestAt: latestAt,
            lastAppliedBefore: before, lastAppliedNow: now, newestSeenAt: newest)
    }

    // B1
    @Test func dropsPushForAnotherAccount() {
        #expect(verdict(pushUID: "someone-else") == .drop)
    }

    @Test func noUidAndNoLockCommandIsNotAppliedBlindly() {
        #expect(verdict(pushId: nil, pushUID: nil, latestId: nil) == .drop)
        #expect(verdict(pushId: "A", pushUID: nil, latestId: nil) == .drop)
        #expect(verdict(pushId: "A", pushUID: nil, latestId: "A") == .apply)
    }

    // B2
    @Test func rereadsWhenAnotherPathAppliedACommandDuringTheRead() {
        #expect(verdict(before: "Z", now: "B") == .reconcileAgain)
    }

    @Test func rereadsWhenTheReadIsOlderThanACommandAlreadySeen() {
        #expect(verdict(latestAt: t0, newest: t1) == .reconcileAgain)
        #expect(verdict(latestAt: t1, newest: t1) == .apply)
    }

    @Test func dropsASupersededPush() {
        #expect(verdict(latestId: "B") == .drop)
    }

    // B3
    @Test func ackForANewerCurrentCommandSupersedesTheTrackedOne() {
        let r = LockDecision.ackResolution(
            trackedId: "A", trackedIssuedAt: t0, ackId: "B", ackResult: "applied",
            commandId: "B", commandAt: t1)
        #expect(r == .superseded)
    }

    @Test func staleAckForAnOlderCommandIsIgnored() {
        let r = LockDecision.ackResolution(
            trackedId: "A", trackedIssuedAt: t1, ackId: "Z", ackResult: "applied",
            commandId: "Z", commandAt: t0)
        #expect(r == .none)
    }

    @Test func ackForTheTrackedCommandResolves() {
        let r = LockDecision.ackResolution(
            trackedId: "A", trackedIssuedAt: t0, ackId: "A", ackResult: "applied",
            commandId: "A", commandAt: t0)
        #expect(r == .resolved(result: "applied"))
    }
}

struct LimitFireGateTests {

    private let day = "2026-09-30"

    @Test func reachedActsOnceAPerDayForTheSameLimitAndPressure() {
        let first = LimitFireGate.nextReachedMarker(stored: nil, day: day, limitMinutes: 5, pressure: "Standard")
        #expect(first != nil)
        // A relaunch / re-save re-fires the event: dropped, so no re-lock after a Release.
        #expect(LimitFireGate.nextReachedMarker(stored: first, day: day, limitMinutes: 5, pressure: "Standard") == nil)
    }

    @Test func reachedActsAgainOnANewDay() {
        let yesterday = LimitFireGate.nextReachedMarker(stored: nil, day: "2026-09-29", limitMinutes: 5, pressure: "Standard")
        #expect(LimitFireGate.nextReachedMarker(stored: yesterday, day: day, limitMinutes: 5, pressure: "Standard") != nil)
    }

    @Test func reachedActsAgainWhenTheLimitOrPressureIsChanged() {
        let m = LimitFireGate.nextReachedMarker(stored: nil, day: day, limitMinutes: 30, pressure: "Standard")
        #expect(LimitFireGate.nextReachedMarker(stored: m, day: day, limitMinutes: 5, pressure: "Standard") != nil)
        #expect(LimitFireGate.nextReachedMarker(stored: m, day: day, limitMinutes: 30, pressure: "Off") != nil)
    }

    @Test func warningsOnlyFireAboveTheHighestAlreadyFired() {
        let m = LimitFireGate.nextWarningMarker(stored: nil, day: day, limitMinutes: 30, minutes: 25)
        #expect(m != nil)
        // The burst's lower tiers, and a repeat of the same one, are dropped whatever the order.
        #expect(LimitFireGate.nextWarningMarker(stored: m, day: day, limitMinutes: 30, minutes: 15) == nil)
        #expect(LimitFireGate.nextWarningMarker(stored: m, day: day, limitMinutes: 30, minutes: 25) == nil)
        // A higher tier reached later in the day still fires.
        #expect(LimitFireGate.nextWarningMarker(stored: m, day: day, limitMinutes: 30, minutes: 28) != nil)
    }

    @Test func warningsResetOnANewDayOrLimit() {
        let m = LimitFireGate.nextWarningMarker(stored: nil, day: "2026-09-29", limitMinutes: 30, minutes: 28)
        #expect(LimitFireGate.nextWarningMarker(stored: m, day: day, limitMinutes: 30, minutes: 15) != nil)
        let n = LimitFireGate.nextWarningMarker(stored: nil, day: day, limitMinutes: 30, minutes: 28)
        #expect(LimitFireGate.nextWarningMarker(stored: n, day: day, limitMinutes: 60, minutes: 30) != nil)
    }

    @Test func malformedMarkerIsTreatedAsNothingFired() {
        #expect(LimitFireGate.nextWarningMarker(stored: "garbage", day: day, limitMinutes: 30, minutes: 15) != nil)
    }

    @Test func dayStampIsLocalCalendarDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let d = cal.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 23, minute: 59))!
        #expect(LimitFireGate.dayStamp(d, calendar: cal) == "2026-09-30")
    }

    // MARK: - Helpers


    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }
    private func at(_ hour: Int, day d: Int = 30) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 9, day: d, hour: hour))!
    }

    // MARK: - intervalDidEnd

    @Test func intervalEndClearsOnlyAtTheRealDayBoundary() {
        let late = cal.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 23, minute: 59, second: 59))!
        #expect(DayBoundary.shouldClearShieldOnIntervalEnd(now: late, lastRaisedAt: at(10), calendar: cal))
        // A stop-induced end mid-day keeps the shield.
        #expect(!DayBoundary.shouldClearShieldOnIntervalEnd(now: at(15), lastRaisedAt: at(10), calendar: cal))
        // A delayed boundary callback after midnight, shield raised the day before: clears.
        #expect(DayBoundary.shouldClearShieldOnIntervalEnd(now: at(0, day: 30), lastRaisedAt: at(10, day: 29), calendar: cal))
    }
}

struct OverLimitTests {
    @Test func savesAfterGoingOverTheLimitAreFlagged() {
        #expect(UserSettingsManager.wasOverLimit(.attentionNeeded))
        #expect(UserSettingsManager.wasOverLimit(.cutOff))
        #expect(UserSettingsManager.wasOverLimit(.snoozedLock))
    }

    @Test func otherSavesAreNot() {
        #expect(!UserSettingsManager.wasOverLimit(.allClear))
        #expect(!UserSettingsManager.wasOverLimit(.noStatus))
    }
}

struct SettingsEventTests {
    private func event(_ from: PressureLevel, _ to: PressureLevel, apps: Bool = false,
                       _ fromMinutes: Int = 60, _ toMinutes: Int = 60) -> DeviceActivityManager.SettingsEvent? {
        UserSettingsManager.settingsEvent(from: from, to: to, appsChanged: apps,
                                          fromMinutes: fromMinutes, toMinutes: toMinutes)
    }

    @Test func turningOffIsReportedAloneWhateverElseChanged() {
        #expect(event(.on, .off, apps: true, 60, 30) == .pressureOff)
    }

    @Test func turningOnIsReportedAsStartedTracking() {
        #expect(event(.off, .on, apps: true, 60, 30) == .pressureOn)
    }

    @Test func changesWhileOffAreNotReported() {
        #expect(event(.off, .off, apps: true, 60, 30) == nil)
    }

    @Test func appsLimitAndBoth() {
        #expect(event(.on, .on, apps: true) == .appsChanged)
        #expect(event(.on, .on, 90, 64) == .limitChanged(fromMinutes: 90, toMinutes: 64))
        #expect(event(.on, .on, apps: true, 45, 120) == .appsAndLimitChanged(fromMinutes: 45, toMinutes: 120))
        #expect(event(.on, .on) == nil)
    }
}

/// Hardcore was removed on 2026-11-22: App Limits are On or Off. On keeps the stored value
/// "Standard" so Firestore, the server and older builds need no migration.
struct PressureLevelTests {
    @Test func onIsStoredAsStandard() {
        #expect(PressureLevel.on.rawValue == "Standard")
        #expect(PressureLevel.on.title == "On")
        #expect(PressureLevel.off.title == "Off")
    }

    @Test func legacyValuesReadAsOnOrOff() {
        #expect(PressureLevel(decodingFirestore: "Standard") == .on)
        #expect(PressureLevel(decodingFirestore: "Hardcore") == .on)
        #expect(PressureLevel(decodingFirestore: "Hard") == .on)
        #expect(PressureLevel(decodingFirestore: "Chill") == .on)
        #expect(PressureLevel(decodingFirestore: "Off") == .off)
        #expect(PressureLevel(decodingFirestore: "garbage") == .off)
    }

    @Test func storedHardcoreIsFlaggedForTheOneTimeMove() throws {
        let hardcore = try JSONDecoder().decode(UserSettings.self, from: Data(#"{"selectedMode":"Hardcore"}"#.utf8))
        #expect(hardcore.pressureLevel == .on)
        #expect(hardcore.wasHardcore)
        let standard = try JSONDecoder().decode(UserSettings.self, from: Data(#"{"selectedMode":"Standard"}"#.utf8))
        #expect(!standard.wasHardcore)
    }

    @Test func onIsWrittenBackAsStandard() throws {
        let hardcore = try JSONDecoder().decode(UserSettings.self, from: Data(#"{"selectedMode":"Hardcore"}"#.utf8))
        let json = try #require(String(data: JSONEncoder().encode(hardcore), encoding: .utf8))
        #expect(json.contains(#""selectedMode":"Standard""#))
    }
}

struct LaunchGateTests {

    @Test func holdsForMinimumDisplayEvenWhenReady() {
        #expect(!LaunchGate.shouldDismiss(elapsed: 0.1, isReady: true, minDisplay: 0.3, cap: 2.5))
        #expect(LaunchGate.shouldDismiss(elapsed: 0.3, isReady: true, minDisplay: 0.3, cap: 2.5))
    }

    @Test func holdsUntilReadyThenCapOverrides() {
        #expect(!LaunchGate.shouldDismiss(elapsed: 2.0, isReady: false, minDisplay: 0.3, cap: 2.5))
        #expect(LaunchGate.shouldDismiss(elapsed: 2.5, isReady: false, minDisplay: 0.3, cap: 2.5))
    }

    @MainActor @Test func neverReadyStillDismissesAtCap() async {
        let gate = LaunchGate(initiallyVisible: true, minDisplay: 0.05, cap: 0.2)
        await gate.run(isReady: { false })
        #expect(!gate.isVisible)
    }

    @MainActor @Test func notShownWhenNotArmedAndWaitReturnsImmediately() async {
        let gate = LaunchGate(initiallyVisible: false)
        #expect(!gate.isVisible)
        await gate.waitUntilDismissed()
    }

    @MainActor @Test func waitUntilDismissedResumesOnDismiss() async {
        let gate = LaunchGate(initiallyVisible: true, minDisplay: 0, cap: 5)
        async let waiter: Void = gate.waitUntilDismissed()
        await gate.run(isReady: { true })
        await waiter
        #expect(!gate.isVisible)
    }
}

struct ActionMessageTests {

    @Test func nilAndEmptyAreAbsent() {
        #expect(ActionMessage.clean(nil) == nil)
        #expect(ActionMessage.clean("") == nil)
    }

    @Test func whitespaceOnlyIsAbsent() {
        #expect(ActionMessage.clean("   \n\t  ") == nil)
    }

    @Test func trimsAndCollapsesNewlinesAndControlCharacters() {
        #expect(ActionMessage.clean("  hi\n\nthere\r\n\u{0007}you  ") == "hi there you")
    }

    @Test func keepsExactlyMaxLength() {
        let s = String(repeating: "a", count: ActionMessage.maxLength)
        #expect(ActionMessage.clean(s) == s)
    }

    @Test func truncatesAtMaxLength() {
        let s = String(repeating: "a", count: ActionMessage.maxLength + 1)
        #expect(ActionMessage.clean(s) == String(repeating: "a", count: ActionMessage.maxLength))
    }

    @Test func emojiAtTheBoundaryIsNeverCutMidSequence() {
        let family = "👨‍👩‍👧"
        let s = String(repeating: "a", count: ActionMessage.maxLength - 1) + family + "zzz"
        let out = ActionMessage.clean(s)
        #expect(out?.count == ActionMessage.maxLength)
        #expect(out?.hasSuffix(family) == true)
    }

    @Test func truncationDoesNotLeaveTrailingSpace() {
        let s = String(repeating: "a", count: ActionMessage.maxLength - 1) + " bbb"
        #expect(ActionMessage.clean(s) == String(repeating: "a", count: ActionMessage.maxLength - 1))
    }
}

struct ActionMessageTransportTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func items(_ url: URL?) -> [String: String] {
        let comps = URLComponents(url: url!, resolvingAgainstBaseURL: false)!
        return Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    @Test func lockURLWithoutMessageHasNoMsg() {
        let q = items(UnlockService.makeLockURL(childUID: "kid", coachUID: "coach", now: now))
        #expect(q["msg"] == nil)
        #expect(q["uid"] == "kid" && q["coach"] == "coach" && q["sig"] != nil)
    }

    @Test func lockURLSignatureIgnoresMessage() {
        let plain = items(UnlockService.makeLockURL(childUID: "kid", coachUID: "coach", now: now))
        let noted = items(UnlockService.makeLockURL(childUID: "kid", coachUID: "coach", message: "hi", now: now))
        #expect(plain["sig"] == noted["sig"])
        #expect(plain["ts"] == noted["ts"])
        #expect(noted["msg"] == "hi")
    }

    @Test func lockURLMessageIsCleanedAndPercentEncoded() {
        let url = UnlockService.makeLockURL(childUID: "kid", coachUID: "coach",
                                            message: "  a&b=c\n d  ", now: now)
        #expect(items(url)["msg"] == "a&b=c d")
        let query = url!.absoluteString.components(separatedBy: "?")[1]
        #expect(query.contains("msg=a%26b%3Dc%20d") || query.contains("msg=a%26b=c%20d"))
    }

    @Test func unlockURLMessageMirrorsLock() {
        let plain = items(UnlockService.makeUnlockURL(childUID: "kid", coachUID: "coach", now: now))
        let noted = items(UnlockService.makeUnlockURL(childUID: "kid", coachUID: "coach", message: " a&b \n c ", now: now))
        #expect(plain["msg"] == nil)
        #expect(plain["sig"] == noted["sig"])
        #expect(noted["msg"] == "a&b c")
        #expect(items(UnlockService.makeUnlockURL(childUID: "kid", coachUID: "coach", message: " ", now: now))["msg"] == nil)
    }

    @Test func lockURLBlankMessageIsOmitted() {
        let q = items(UnlockService.makeLockURL(childUID: "kid", coachUID: "coach", message: " \n ", now: now))
        #expect(q["msg"] == nil)
    }

    @Test func mercyExtraOnlyWhenPresent() {
        #expect(DeviceActivityManager.mercyRequestExtra(message: nil).isEmpty)
        #expect(DeviceActivityManager.mercyRequestExtra(message: "  ").isEmpty)
        #expect(DeviceActivityManager.mercyRequestExtra(message: " more\ntime ") == ["message": "more time"])
    }
}

struct LockMessageTests {

    private func command(_ extra: [String: Any] = [:]) -> LockReconciler.Command? {
        var raw: [String: Any] = ["id": "c1", "action": "lock", "by": "u1", "byName": "Alex Kim"]
        raw.merge(extra) { $1 }
        return LockReconciler.Command(raw)
    }

    @Test func commandWithMessageParsesIt() {
        #expect(command(["message": "Go study"])?.message == "Go study")
    }

    @Test func commandWithoutMessageHasNone() {
        #expect(command()?.message == nil)
    }

    @Test func commandWithEmptyOrWhitespaceMessageHasNone() {
        #expect(command(["message": ""])?.message == nil)
        #expect(command(["message": " \n "])?.message == nil)
    }

    @Test func commandWithNonStringMessageHasNone() {
        #expect(command(["message": 42])?.message == nil)
    }

    @Test func commandMessageIsCleanedAndCapped() {
        let long = String(repeating: "a", count: 100)
        #expect(command(["message": "a\nb"])?.message == "a b")
        #expect(command(["message": long])?.message?.count == ActionMessage.maxLength)
    }

    @Test func messageDoesNotAffectCommandIdentity() {
        let c = command(["message": "hi"])
        #expect(c?.id == "c1")
        #expect(c?.action == .lock)
    }

    @Test func bannerTextNeedsAMessage() {
        #expect(ActionMessage.lockBannerText(coachFirstName: "Alex", message: nil) == nil)
        #expect(ActionMessage.lockBannerText(coachFirstName: "Alex", message: "  ") == nil)
        #expect(ActionMessage.lockBannerText(coachFirstName: "Alex", message: "Go study") == "Alex: Go study")
    }

    @Test func notificationBodyQuotesMessageElseKeepsHint() {
        #expect(ActionMessage.lockNotificationBody(message: "Go study") == "Locked your apps 🔒 \u{201C}Go study\u{201D}")
        #expect(ActionMessage.lockNotificationBody(message: nil) == "Locked your apps 🔒 Head to a Peer's profile to ask for 10 more minutes.")
    }

    @Test func lockMessageStoreRoundTripsAndClears() {
        let saved = LocalSettingsStore.lockMessage
        defer { LocalSettingsStore.lockMessage = saved }
        LocalSettingsStore.lockMessage = "Go study"
        #expect(LocalSettingsStore.lockMessage == "Go study")
        LocalSettingsStore.lockMessage = nil
        #expect(LocalSettingsStore.lockMessage == nil)
    }

    @Test func snoozeRequestMessageNeedsCoachStillRequested() {
        let data: [String: Any] = [
            "snoozeRequestedCoachIds": ["c1"],
            "snoozeRequestMessages": ["c1": "  one\nmore  ", "c2": "other"],
        ]
        #expect(ActionMessage.snoozeRequestMessage(from: data, coachUID: "c1") == "one more")
        #expect(ActionMessage.snoozeRequestMessage(from: data, coachUID: "c2") == nil) // not requested
        #expect(ActionMessage.snoozeRequestMessage(from: data, coachUID: nil) == nil)
    }

    @Test func snoozeRequestMessageIgnoresStaleOrMalformed() {
        // Request cleared but map entry lingering.
        #expect(ActionMessage.snoozeRequestMessage(
            from: ["snoozeRequestedCoachIds": [String](), "snoozeRequestMessages": ["c1": "hi"]], coachUID: "c1") == nil)
        #expect(ActionMessage.snoozeRequestMessage(from: ["snoozeRequestedCoachIds": ["c1"]], coachUID: "c1") == nil)
        #expect(ActionMessage.snoozeRequestMessage(
            from: ["snoozeRequestedCoachIds": ["c1"], "snoozeRequestMessages": ["c1": 5]], coachUID: "c1") == nil)
        #expect(ActionMessage.snoozeRequestMessage(
            from: ["snoozeRequestedCoachIds": ["c1"], "snoozeRequestMessages": ["c1": " "]], coachUID: "c1") == nil)
    }
}

struct CoachActionDisplayTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let yesterday = Date(timeIntervalSince1970: 1_800_000_000 - 2 * 86_400)
    private let note = ["message": "exam at 4", "by": "A", "byName": "Alex Kim", "lockId": "L1"]

    private func lockCommand(_ extra: [String: Any] = [:]) -> [String: Any] {
        var c: [String: Any] = ["id": "L1", "action": "lock", "by": "A", "byName": "Alex Kim"]
        c.merge(extra) { $1 }
        return c
    }

    private func unlockCommand(_ extra: [String: Any] = [:]) -> [String: Any] {
        var c: [String: Any] = ["id": "U1", "action": "unlock", "by": "B", "byName": "Bea Lee"]
        c.merge(extra) { $1 }
        return c
    }

    private func derive(_ data: [String: Any], cache: LockNoteCache? = nil) -> [String: CoachActionDisplay] {
        CoachActionDisplay.derive(from: data, uid: "me", cache: cache, now: now)
    }

    private func cache(by: String = "A", at: Date? = nil, uid: String = "me") -> LockNoteCache {
        LockNoteCache(uid: uid, lockId: "L1", by: by, byName: "Alex Kim", message: "cached note", at: at ?? now)
    }

    @Test func coachLockBadgesTheLockerOnlyWithItsNote() {
        let r = derive(["traineeStatus": "cutOff", "lockedByUID": "A", "lockCommand": lockCommand(["message": "exam at 4"])])
        #expect(r == ["A": CoachActionDisplay(lock: .active, lockNote: "exam at 4", lockId: "L1")])
    }

    @Test func coachLockWithoutNoteHasBadgeButNoNote() {
        let r = derive(["traineeStatus": "cutOff", "lockedByUID": "A", "lockCommand": lockCommand()])
        #expect(r["A"]?.lock == .active)
        #expect(r["A"]?.lockNote == nil)
    }

    @Test func uncoachedLockHasNoBadgeEvenWithStaleLockCommand() {
        let r = derive(["traineeStatus": "cutOff", "lockCommand": lockCommand(["message": "old"])])
        #expect(r.isEmpty)
    }

    @Test func snoozeWithServerLockNoteBadgesLockerGreyAndHalosSnoozer() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand(["lockNote": note])])
        #expect(r["A"] == CoachActionDisplay(lock: .snoozed, halo: false, lockNote: "exam at 4", snoozedByName: "Bea Lee"))
        #expect(r["B"] == CoachActionDisplay(lock: nil, halo: true))
    }

    @Test func snoozeMessageIsOnTheSnoozersHaloOnly() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand(["message": "10 min, go"])])
        #expect(r["B"]?.snoozeNote == "10 min, go")
        #expect(r["B"]?.snoozeId == "U1")
        #expect(r["B"]?.lockNote == nil)
    }

    @Test func snoozeMessageDoesNotReplaceTheLockNote() {
        let r = derive(["traineeStatus": "snoozedLock",
                        "lockCommand": unlockCommand(["by": "A", "message": "go", "lockNote": note])])
        #expect(r["A"]?.lockNote == "exam at 4")
        #expect(r["A"]?.snoozeNote == "go")
    }

    @Test func endedSnoozeKeepsTheNoteButNotTheDefaultOpenKey() {
        let r = derive(["traineeStatus": "cutOff", "lockCommand": unlockCommand(["message": "go"])])
        #expect(r["B"]?.snoozeNote == "go")
        #expect(r["B"]?.snoozeId == nil)
    }

    @Test func snoozeWithoutMessageHasNoNoteOrKey() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand()])
        #expect(r["B"] == CoachActionDisplay(lock: nil, halo: true))
    }

    @Test func snoozeWithoutServerNoteFallsBackToTodaysPhoneCache() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand()], cache: cache())
        #expect(r["A"]?.lock == .snoozed)
        #expect(r["A"]?.lockNote == "cached note")
        #expect(r["B"]?.halo == true)
    }

    @Test func serverNoteWinsOverCache() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand(["lockNote": note])],
                       cache: cache(by: "C"))
        #expect(r["A"]?.lockNote == "exam at 4")
        #expect(r["C"] == nil)
    }

    @Test func yesterdaysCacheShowsNothingButTheHalo() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand()], cache: cache(at: yesterday))
        #expect(r["A"] == nil)
        #expect(r["B"]?.halo == true)
    }

    @Test func cacheForAnotherUserIsIgnored() {
        let r = derive(["traineeStatus": "snoozedLock", "lockCommand": unlockCommand()], cache: cache(uid: "someoneElse"))
        #expect(r["A"] == nil)
    }

    @Test func lockNoteOnALockCommandIsIgnored() {
        let r = derive(["traineeStatus": "cutOff", "lockedByUID": "A", "lockCommand": lockCommand(["lockNote": note])])
        #expect(r == ["A": CoachActionDisplay(lock: .active, lockId: "L1")])
    }

    @Test func snoozeEndedAutoRelockKeepsGreyBadgeAndHaloWithoutActiveBadge() {
        let r = derive(["traineeStatus": "cutOff", "lockCommand": unlockCommand(["lockNote": note])])
        #expect(r["A"]?.lock == .snoozed)
        #expect(r["B"]?.halo == true)
        #expect(!r.values.contains { $0.lock == .active })
    }

    @Test func lockerWhoAlsoSnoozedIsOneEntryWithHaloAndNoGreyLock() {
        let r = derive(["traineeStatus": "snoozedLock",
                        "lockCommand": unlockCommand(["by": "A", "byName": "Alex Kim", "message": "go", "lockNote": note])])
        #expect(r.count == 1)
        #expect(r["A"]?.halo == true)
        #expect(r["A"]?.lock == nil)
        #expect(r["A"]?.haloTooltip(coachFirstName: "Alex") == "\u{201C}go\u{201D}")
        #expect(r["A"]?.receivedNotes == ["exam at 4", "go"])
    }

    @Test func sameCoachHaloWithoutASnoozeNoteFallsBack() {
        let r = derive(["traineeStatus": "snoozedLock",
                        "lockCommand": unlockCommand(["by": "A", "byName": "Alex Kim", "lockNote": note])])
        #expect(r["A"]?.lock == nil)
        #expect(r["A"]?.haloTooltip(coachFirstName: "Alex") == "Alex gave you 10 minutes. Enjoy the break!")
    }

    @Test func allClearAndNoStatusShowNothing() {
        #expect(derive(["traineeStatus": "allClear", "lockCommand": unlockCommand(["lockNote": note])]).isEmpty)
        #expect(derive(["traineeStatus": "noStatus"]).isEmpty)
        #expect(derive(["traineeStatus": "attentionNeeded", "lockedByUID": "A"]).isEmpty)
    }

    // MARK: cache updates

    @Test func cacheIsSetByACoachLockWithANote() {
        let u = CoachActionDisplay.cacheUpdate(
            from: ["traineeStatus": "cutOff", "lockedByUID": "A", "lockCommand": lockCommand(["message": "exam at 4"])],
            uid: "me", now: now)
        #expect(u == .set(LockNoteCache(uid: "me", lockId: "L1", by: "A", byName: "Alex Kim", message: "exam at 4", at: now)))
    }

    @Test func cacheIsKeptThroughASnooze() {
        #expect(CoachActionDisplay.cacheUpdate(from: ["traineeStatus": "snoozedLock"], uid: "me", now: now) == .keep)
    }

    @Test func cacheIsClearedByAnUnnotedLock() {
        // Otherwise an earlier coach's note resurfaces as the grey badge during this lock's snooze.
        #expect(CoachActionDisplay.cacheUpdate(
            from: ["traineeStatus": "cutOff", "lockedByUID": "A", "lockCommand": lockCommand()], uid: "me", now: now) == .clear)
    }

    @Test func cacheIsClearedWhenTheEpisodeEnds() {
        for status in ["allClear", "noStatus", "attentionNeeded"] {
            #expect(CoachActionDisplay.cacheUpdate(from: ["traineeStatus": status], uid: "me", now: now) == .clear)
        }
    }

    // MARK: tooltip copy

    @Test func tooltipCopy() {
        #expect(CoachActionDisplay(lock: .active, lockNote: "hi").tooltip(coachFirstName: "Alex")
                == "\u{201C}hi\u{201D}")
        #expect(CoachActionDisplay(lock: .active).tooltip(coachFirstName: "Alex")
                == "Alex locked your apps. Open their profile to ask for 10 more minutes.")
        #expect(CoachActionDisplay(lock: .snoozed, lockNote: "hi", snoozedByName: "Bea Lee").tooltip(coachFirstName: "Alex")
                == "\u{201C}hi\u{201D}")
        #expect(CoachActionDisplay(lock: .snoozed).tooltip(coachFirstName: "Alex")
                == "Alex locked your apps, then gave you 10 minutes.")
        #expect(ActionMessage.snoozeRequestTooltip(firstName: "Sam", note: "please, 10 min") == "\u{201C}please, 10 min\u{201D}")
        #expect(ActionMessage.snoozeRequestTooltip(firstName: "Sam", note: nil)
                == "Sam is asking for more time — open their profile to give them 10 minutes.")
        #expect(CoachActionDisplay(lock: nil, halo: true).tooltip(coachFirstName: "Bea") == nil)
        #expect(CoachActionDisplay(lock: nil, halo: true, snoozeNote: "go").haloTooltip(coachFirstName: "Alex") == "\u{201C}go\u{201D}")
        #expect(CoachActionDisplay(lock: nil, halo: true).haloTooltip(coachFirstName: "Alex") == "Alex gave you 10 minutes. Enjoy the break!")
    }

    @Test func activeLockCarriesLockIdForDefaultOpen() {
        let data: [String: Any] = ["traineeStatus": "cutOff", "lockedByUID": "c1",
                                   "lockCommand": ["id": "L1", "action": "lock", "by": "c1", "message": "hi"]]
        let d = CoachActionDisplay.derive(from: data, uid: "me", cache: nil, now: Date())
        #expect(d["c1"]?.lockId == "L1")
    }
}

struct AppBadgeTests {
    private func trainee(_ status: TraineeStatus, askingMe: Bool = false) -> StatusCenterPerson {
        StatusCenterPerson(id: UUID().uuidString, name: "Sam Lee", profileImageURL: nil,
                           isCoach: false, isTrainee: true, traineeStatus: status, streakDays: 0,
                           timeLimitMinutes: 30, pressureLevel: .on, lockedByName: nil,
                           isRequestingSnoozeFromMe: askingMe)
    }

    @Test func countsWhatIsWaitingOnMe() {
        let trainees = [
            trainee(.attentionNeeded),
            trainee(.cutOff, askingMe: true),
            trainee(.cutOff),                          // cut off, asked nobody (or another coach)
            trainee(.snoozedLock, askingMe: true),     // already has extra time
            trainee(.allClear),
        ]
        #expect(AppBadge.count(trainees: trainees, incomingFriendRequests: 2, incomingRoleRequests: 1) == 5)
        #expect(AppBadge.count(trainees: [], incomingFriendRequests: 0, incomingRoleRequests: 0) == 0)
    }

    @Test func readsTheBadgeAPushCarried() {
        #expect(AppBadge.count(fromPush: ["badge": "3"]) == 3)
        #expect(AppBadge.count(fromPush: ["type": "traineeStatus"]) == nil)
        #expect(AppBadge.count(fromPush: ["badge": "x"]) == nil)
    }
}

struct PermissionsTests {
    @Test func mapsEveryNotificationStatus() {
        #expect(NotificationAccess(.notDetermined) == .notAsked)
        #expect(NotificationAccess(.provisional) == .quiet)
        #expect(NotificationAccess(.authorized) == .alerts)
        #expect(NotificationAccess(.ephemeral) == .alerts)
        #expect(NotificationAccess(.denied) == .denied)
    }

    @Test func bannersAndSoundsOffInSettingsReadsAsQuiet() {
        #expect(NotificationAccess(.authorized, alertStyle: .none, sound: .disabled) == .quietBySettings)
        #expect(NotificationAccess(.authorized, alertStyle: .none, sound: .enabled) == .alerts)   // still buzzes
        #expect(NotificationAccess(.authorized, alertStyle: .banner, sound: .disabled) == .alerts)
        #expect(NotificationAction(.quietBySettings) == .openSettings)
        #expect(PermissionGap(notifications: .quietBySettings, screenTimeApproved: true).isEmpty)
    }

    @Test func quietAndAlertsBothLetLocksApplyWhileClosed() {
        #expect(NotificationAccess.quiet.locksWorkWhileClosed)
        #expect(NotificationAccess.alerts.locksWorkWhileClosed)
        #expect(!NotificationAccess.denied.locksWorkWhileClosed)
        #expect(!NotificationAccess.notAsked.locksWorkWhileClosed)
    }

    @Test func buttonPerState() {
        #expect(NotificationAction(.notAsked) == .askForAlerts)
        #expect(NotificationAction(.quiet) == .askForAlerts)
        #expect(NotificationAction(.denied) == .openSettings)
        #expect(NotificationAction(.alerts) == .none)
    }

    @Test func remindsOnlyWhenNotificationsOffOrScreenTimeOff() {
        #expect(PermissionGap(notifications: .alerts, screenTimeApproved: true).isEmpty)
        #expect(PermissionGap(notifications: .quiet, screenTimeApproved: true).isEmpty)
        #expect(!PermissionGap(notifications: .notAsked, screenTimeApproved: true).isEmpty)
        // Onboarding still offers full alerts to quiet users.
        #expect(!PermissionGap(notifications: .quiet, screenTimeApproved: true).nothingToOffer)
        #expect(PermissionGap(notifications: .alerts, screenTimeApproved: true).nothingToOffer)
        #expect(PermissionGap(notifications: .quietBySettings, screenTimeApproved: true).nothingToOffer)
        #expect(!PermissionGap(notifications: .alerts, screenTimeApproved: false).isEmpty)
        #expect(!PermissionGap(notifications: .denied, screenTimeApproved: true).isEmpty)
    }
}

// MARK: - Peers (2026-11-22)

struct PeerActionTests {
    private func action(friends: Bool = true, peer: Bool = false, incoming: Bool = false, outgoing: Bool = false) -> FriendProfileViewModel.ActionConfig {
        FriendProfileViewModel.peerAction(friends: friends, isPeer: peer, incoming: incoming, outgoing: outgoing)
    }

    @Test func notFriendsCantAdd() {
        let a = action(friends: false)
        #expect(a.title == "Add as Peer" && !a.enabled)
    }

    @Test func eachState() {
        #expect(action().title == "Add as Peer")
        #expect(action(peer: true).title == "Remove Peer" && action(peer: true).isDestructive)
        #expect(action(incoming: true).title == "Accept Peer" && action(incoming: true).secondaryTitle == "Decline")
        #expect(action(outgoing: true).title == "Requested" && !action(outgoing: true).enabled)
    }

    private func limited(mine: Int = 0, theirs: Int = 0, incoming: Bool = false, peer: Bool = false) -> FriendProfileViewModel.ActionConfig {
        FriendProfileViewModel.peerAction(friends: true, isPeer: peer, incoming: incoming, outgoing: false,
                                          myPeerCount: mine, theirPeerCount: theirs, theirFirstName: "Sam")
    }

    @Test func peerLimitGreysOutAddAndAccept() {
        let theirs = limited(theirs: 10)
        #expect(theirs.title == "Sam has the max 10 Peers" && !theirs.enabled)
        let mine = limited(mine: 10, theirs: 10)
        #expect(mine.title == "You have the max 10 Peers" && !mine.enabled)
        let accept = limited(theirs: 10, incoming: true)
        #expect(!accept.enabled && accept.secondaryTitle == "Decline" && accept.secondaryEnabled)
        #expect(limited(mine: 9, theirs: 9).title == "Add as Peer")
        #expect(limited(mine: 10, peer: true).title == "Remove Peer")
    }

    @Test func peerCountIsTheUnionWithoutSelf() {
        var s = UserSettings()
        s.coachIds = ["a", "b", "me"]
        s.traineeIds = ["b", "c"]
        #expect(FriendProfileViewModel.peerCount(s, excluding: "me") == 3)
    }
}

struct PeerOrderTests {
    private func person(_ id: String, _ status: TraineeStatus, asking: Bool = false) -> StatusCenterPerson {
        StatusCenterPerson(id: id, name: id, profileImageURL: nil, isCoach: true, isTrainee: true,
                           traineeStatus: status, streakDays: 0, timeLimitMinutes: 30, pressureLevel: .on,
                           lockedByName: nil, isRequestingSnoozeFromMe: asking)
    }

    @Test func needsAttentionThenWhoLockedMeThenTheRest() {
        let peers = [person("clear", .allClear), person("locker", .allClear), person("over", .attentionNeeded),
                     person("asking", .cutOff, asking: true), person("cut", .cutOff), person("off", .noStatus)]
        let ids = PeerOrder.sorted(peers, lockedMeId: "locker").map(\.id)
        #expect(ids == ["over", "asking", "locker", "cut", "clear", "off"])
    }
}

struct AppVersionGateTests {
    @Test func olderBuildsMustUpdate() {
        #expect(AppVersionGate.isUpdateRequired(currentBuild: 5, minimumBuild: 6))
        #expect(!AppVersionGate.isUpdateRequired(currentBuild: 6, minimumBuild: 6))
        #expect(!AppVersionGate.isUpdateRequired(currentBuild: 7, minimumBuild: 6))
    }

    @Test func unknownIsAllowed() {
        #expect(!AppVersionGate.isUpdateRequired(currentBuild: nil, minimumBuild: 6))
        #expect(!AppVersionGate.isUpdateRequired(currentBuild: 5, minimumBuild: nil))
    }
}

struct AnnouncementTests {
    private let base: [String: Any] = ["id": "survey-dec", "title": "Got 2 minutes?", "body": "Tell us how Peers are going."]

    @Test func parsesTextOnlyAndLinkButton() throws {
        let plain = try #require(AppVersionGate.parseAnnouncement(base))
        #expect(plain.button == nil && plain.url == nil)

        var linked = base
        linked["button"] = "Take the survey"
        linked["url"] = "https://forms.gle/abc"
        let a = try #require(AppVersionGate.parseAnnouncement(linked))
        #expect(a.button == "Take the survey" && a.url?.absoluteString == "https://forms.gle/abc")
    }

    @Test func dropsBadLinksAndRejectsMissingText() {
        var badURL = base
        badURL["button"] = "Open"
        badURL["url"] = "javascript:alert(1)"
        #expect(AppVersionGate.parseAnnouncement(badURL)?.button == nil)

        var buttonOnly = base
        buttonOnly["button"] = "Open"
        #expect(AppVersionGate.parseAnnouncement(buttonOnly)?.button == nil)

        var noTitle = base
        noTitle["title"] = "  "
        #expect(AppVersionGate.parseAnnouncement(noTitle) == nil)
    }

    @Test func showsOncePerIdWithinBuildRange() throws {
        var ranged = base
        ranged["maxBuild"] = 6
        let a = try #require(AppVersionGate.parseAnnouncement(ranged))
        #expect(AppVersionGate.shouldShow(a, currentBuild: 6, seenIds: []))
        #expect(!AppVersionGate.shouldShow(a, currentBuild: 7, seenIds: []))
        #expect(!AppVersionGate.shouldShow(a, currentBuild: 6, seenIds: ["survey-dec"]))
        #expect(!AppVersionGate.shouldShow(a, currentBuild: nil, seenIds: []))
        let open = try #require(AppVersionGate.parseAnnouncement(base))
        #expect(AppVersionGate.shouldShow(open, currentBuild: nil, seenIds: []))
    }
}

struct RoleRequestDecodingTests {
    @Test func peerAndLegacyRolesDecode() throws {
        for role in ["peer", "coach", "trainee"] {
            let decoded = try JSONDecoder().decode([RoleRequestRole].self, from: Data(#"["\#(role)"]"#.utf8))
            #expect(decoded.first?.rawValue == role)
        }
    }
}

struct ReceivedNotesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func store() -> UserDefaults {
        let name = "ReceivedNotesTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func keepsTodaysNotesPerPeerNewestFirstWithoutDuplicates() {
        let d = store()
        #expect(ReceivedNotes.record(peerId: "sam", kind: .lock, note: "phone down", at: now.addingTimeInterval(-3600), defaults: d, now: now, calendar: cal))
        #expect(ReceivedNotes.record(peerId: "sam", kind: .extraTime, note: " ok  fine ", at: now.addingTimeInterval(-60), defaults: d, now: now, calendar: cal))
        // Same note from the listener and the push: once.
        #expect(!ReceivedNotes.record(peerId: "sam", kind: .lock, note: "phone down", defaults: d, now: now, calendar: cal))
        #expect(!ReceivedNotes.record(peerId: "sam", kind: .askForTime, note: "   ", defaults: d, now: now, calendar: cal))
        ReceivedNotes.record(peerId: "alex", kind: .lock, note: "not Sam", defaults: d, now: now, calendar: cal)
        let today = ReceivedNotes.today(from: "sam", defaults: d, now: now, calendar: cal)
        #expect(today.map(\.line) == ["⏳ ok fine", "🔒 phone down"])
    }

    @Test func clearsAtMidnight() {
        let d = store()
        let yesterday = cal.startOfDay(for: now).addingTimeInterval(-60)
        #expect(!ReceivedNotes.record(peerId: "sam", kind: .lock, note: "old", at: yesterday, defaults: d, now: now, calendar: cal))
        ReceivedNotes.record(peerId: "sam", kind: .lock, note: "today", defaults: d, now: now, calendar: cal)
        let tomorrow = cal.startOfDay(for: now).addingTimeInterval(24 * 3600 + 60)
        #expect(ReceivedNotes.today(from: "sam", defaults: d, now: tomorrow, calendar: cal).isEmpty)
    }

    @Test func recordsFromPushes() {
        let d = store()
        ReceivedNotes.record(fromPush: ["type": "lock", "by": "sam", "cmd": "c1", "message": "stop"], defaults: d)
        ReceivedNotes.record(fromPush: ["type": "mercyRequest", "uid": "kim", "message": "just 10"], defaults: d)
        ReceivedNotes.record(fromPush: ["type": "traineeStatus", "uid": "kim", "message": "x"], defaults: d)
        #expect(ReceivedNotes.today(from: "sam", defaults: d).map(\.line) == ["🔒 stop"])
        #expect(ReceivedNotes.today(from: "kim", defaults: d).map(\.line) == ["🛐 just 10"])
    }
}

struct TodayFeedTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func store() -> UserDefaults { UserDefaults(suiteName: "TodayFeedTests.\(UUID().uuidString)")! }

    @Test func newestFirstOncePerNotification() {
        let d = store()
        #expect(TodayFeed.record(id: "a", title: "Sam", body: "Locked your apps 🔒 \u{201C}phone down\u{201D}",
                                 at: now.addingTimeInterval(-600), defaults: d, now: now, calendar: cal))
        #expect(TodayFeed.record(id: "b", title: "Kim", body: "Hit their limit", at: now.addingTimeInterval(-60),
                                 defaults: d, now: now, calendar: cal))
        // The extension and Notification Center both hand over the same request: once.
        #expect(!TodayFeed.record(id: "a", title: "Sam", body: "x", defaults: d, now: now, calendar: cal))
        #expect(!TodayFeed.record(id: "c", title: " ", body: "", defaults: d, now: now, calendar: cal))
        #expect(TodayFeed.items(defaults: d, now: now, calendar: cal).map(\.id) == ["b", "a"])
    }

    @Test func dismissedStaysHiddenTodayEvenIfSweptAgain() {
        let d = store()
        TodayFeed.record(id: "a", title: "Sam", body: "Locked your apps", at: now, defaults: d, now: now, calendar: cal)
        TodayFeed.record(id: "b", title: "Kim", body: "Hit their limit", at: now, defaults: d, now: now, calendar: cal)
        TodayFeed.dismiss(id: "a", defaults: d, now: now, calendar: cal)
        // Notification Center still holds it; the sweep must not bring it back.
        #expect(!TodayFeed.record(id: "a", title: "Sam", body: "Locked your apps", at: now, defaults: d, now: now, calendar: cal))
        #expect(TodayFeed.items(defaults: d, now: now, calendar: cal).map(\.id) == ["b"])
    }

    @Test func clearsAtMidnight() {
        let d = store()
        let start = cal.startOfDay(for: now)
        #expect(!TodayFeed.record(id: "old", title: "Sam", body: "yesterday", at: start.addingTimeInterval(-60),
                                  defaults: d, now: now, calendar: cal))
        TodayFeed.record(id: "new", title: "Sam", body: "today", defaults: d, now: now, calendar: cal)
        #expect(TodayFeed.items(defaults: d, now: start.addingTimeInterval(86_400 + 60), calendar: cal).isEmpty)
    }
}
