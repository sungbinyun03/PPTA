//
//  StatusCenterViewModel.swift
//  PPTAMinimal
//
//  Created by Assistant on 12/21/25.
//

// ============================================================
// ℹ️  NOTE — STILL ACTIVELY USED (not dead code)
// ============================================================
// Despite the name, StatusCenterViewModel is NOT tied to the
// removed Status Center tab. It is still used by TraineeCoachView
// (shown on the Home tab) to load the Peers row.
//
// Peers (2026-11-22): a peer is stored as a mutual coach + trainee
// link, so `peers` is everyone in coachIds ∪ traineeIds. `trainees`
// and `coaches` both hold that same set (kept so code that asks "my
// coaches" for lock badges and "my trainees" for statuses still works).
//
// If you ever remove TraineeCoachView, this file can be deleted.
// Do NOT delete it just because the Status Center tab is gone.
// ============================================================

import Foundation
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class StatusCenterViewModel: ObservableObject {
    @Published var trainees: [StatusCenterPerson] = []
    @Published var coaches: [StatusCenterPerson] = []

    /// Everyone I'm peers with, with their live status. Same people as `trainees` and `coaches`.
    var peers: [StatusCenterPerson] { trainees }
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isPerformingAction = false

    /// Used by the Coaches list to enable "Request Mercy" when the current user is cut off.
    @Published var isCurrentUserCutOff = false

    /// Per-coach lock badge / snooze halo / received lock note, keyed by coach UID. Fed by the
    /// read-only listener on my own `userSettings` doc.
    @Published private(set) var coachActions: [String: CoachActionDisplay] = [:]

    /// True once the own-settings listener has delivered, so `coachActions` is real rather than the
    /// empty default. `refresh()` can set `isCurrentUserCutOff` first; callers that branch on "is this
    /// a coach lock" wait for this.
    @Published private(set) var hasOwnSettingsSnapshot = false

    /// Bumped whenever today's received notes change (`ReceivedNotes`), so views re-read them.
    @Published private(set) var notesVersion = 0
    private var notesObserver: NSObjectProtocol?

    private let usersRepo = UserRepository()
    private let settingsRepo = UserSettingsRepository()
    private let firestoreService = FirestoreService() // for phone->uid fallback
    private let db = Firestore.firestore()
    private var traineeListeners: [ListenerRegistration] = []
    private var ownSettingsListener: ListenerRegistration?
    private var ownSettingsListenerUid: String?

    private var currentUserId: String? { Auth.auth().currentUser?.uid }

    func refresh() async {
        guard let uid = currentUserId else {
            detachOwnSettingsListener()
            return
        }
        attachOwnSettingsListener(for: uid)
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil

        do {
            let mySettings = try await settingsRepo.fetchSettings(for: uid) ?? UserSettings()
            isCurrentUserCutOff = (mySettings.traineeStatus == .cutOff)

            var coachIds = mySettings.coachIds
            var traineeIds = mySettings.traineeIds

            // Temporary fallback during migration: resolve phone-based lists to uids.
            if coachIds.isEmpty && !mySettings.coaches.isEmpty {
                coachIds = try await resolvePhonesToUids(mySettings.coaches.map(\.phoneNumber))
            }
            if traineeIds.isEmpty && !mySettings.trainees.isEmpty {
                traineeIds = try await resolvePhonesToUids(mySettings.trainees.map(\.phoneNumber))
            }

            // Peers: either list (a half-written link still shows; the server writes both).
            let peerIds = Array(Set(coachIds + traineeIds))
            let peerPeople = try await fetchPeople(for: peerIds, mySettings: mySettings)

            coaches = peerPeople.map { p in
                StatusCenterPerson(
                    id: p.id,
                    name: p.name,
                    profileImageURL: p.profileImageURL,
                    isCoach: true,
                    isTrainee: true,
                    traineeStatus: nil,
                    streakDays: p.streakDays,
                    timeLimitMinutes: p.timeLimitMinutes,
                    pressureLevel: p.pressureLevel,
                    lockedByName: nil
                )
            }

            trainees = peerPeople.map { p in
                StatusCenterPerson(
                    id: p.id,
                    name: p.name,
                    profileImageURL: p.profileImageURL,
                    isCoach: true,
                    isTrainee: true,
                    traineeStatus: p.traineeStatus,
                    streakDays: p.streakDays,
                    timeLimitMinutes: p.timeLimitMinutes,
                    pressureLevel: p.pressureLevel,
                    lockedByName: p.lockedByName,
                    isRequestingSnoozeFromMe: p.isRequestingSnoozeFromMe,
                    monitoredAppNames: p.monitoredAppNames
                )
            }

            // Attach real-time listeners so peers' status changes show without pulling to refresh.
            let resolvedTraineeIds = peerIds.filter { $0 != uid }
            attachTraineeListeners(for: resolvedTraineeIds)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Real-time own-settings listener

    /// Read-only: it never writes, and never goes through `UserSettingsManager`. `lockedByUID` is in
    /// the `UserSettings` Codable, so a full-doc save from here could write a stale locker back.
    /// Reads the raw dictionary because `lockCommand` and its note are not in the Codable.
    private func attachOwnSettingsListener(for uid: String) {
        if notesObserver == nil {
            notesObserver = NotificationCenter.default.addObserver(
                forName: ReceivedNotes.didChange, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.notesVersion += 1 }
            }
        }
        guard ownSettingsListenerUid != uid else { return }
        detachOwnSettingsListener()
        ownSettingsListenerUid = uid

        ownSettingsListener = db.collection("userSettings").document(uid)
            .addSnapshotListener { [weak self] snapshot, _ in
                guard let self, let snapshot, let data = snapshot.data() else { return }
                let now = Date()

                // A cached snapshot may predate the lock, so it must not rewrite the note cache.
                if !snapshot.metadata.isFromCache {
                    switch CoachActionDisplay.cacheUpdate(from: data, uid: uid, now: now) {
                    case .keep: break
                    case .clear: LockNoteCache.save(nil, uid: uid)
                    case .set(let cache): LockNoteCache.save(cache, uid: uid)
                    }
                }

                let actions = CoachActionDisplay.derive(
                    from: data, uid: uid, cache: LockNoteCache.load(uid: uid), now: now
                )
                // Keep the day's notes on this phone for each Peer's profile.
                for (peerId, a) in actions {
                    ReceivedNotes.record(peerId: peerId, kind: .lock, note: a.lockNote)
                    ReceivedNotes.record(peerId: peerId, kind: .extraTime, note: a.snoozeNote)
                }
                if self.coachActions != actions { self.coachActions = actions }
                if !self.hasOwnSettingsSnapshot { self.hasOwnSettingsSnapshot = true }

                let isCutOff = (TraineeStatus(rawValue: data["traineeStatus"] as? String ?? "") ?? .noStatus) == .cutOff
                if self.isCurrentUserCutOff != isCutOff { self.isCurrentUserCutOff = isCutOff }
            }
    }

    private func detachOwnSettingsListener() {
        ownSettingsListener?.remove()
        ownSettingsListener = nil
        ownSettingsListenerUid = nil
        coachActions = [:]
        hasOwnSettingsSnapshot = false
    }

    // MARK: - Today's notes (on this phone)

    /// Today's notes from this Peer, newest first, as shown on their profile.
    func todaysNotes(from peerId: String) -> [String] {
        _ = notesVersion
        return ReceivedNotes.today(from: peerId).map(\.line)
    }

    /// This Peer's most recent note today, for the badge tooltips on Home.
    func latestNote(from peerId: String) -> String? {
        _ = notesVersion
        return ReceivedNotes.today(from: peerId).first?.note
    }

    // MARK: - Real-time trainee status listeners

    private func attachTraineeListeners(for traineeIds: [String]) {
        // Remove stale listeners before attaching fresh ones.
        traineeListeners.forEach { $0.remove() }
        traineeListeners = []

        for traineeId in traineeIds {
            let listener = db.collection("userSettings").document(traineeId)
                .addSnapshotListener { [weak self] snapshot, _ in
                    guard let self, let data = snapshot?.data() else { return }

                    let rawStatus = data["traineeStatus"] as? String ?? ""
                    let newStatus = TraineeStatus(rawValue: rawStatus) ?? .noStatus
                    let isTracking = data["isTracking"] as? Bool ?? false
                    let effectiveStatus: TraineeStatus = isTracking ? newStatus : .noStatus
                    let lockedByName = data["lockedByName"] as? String
                    let requestedCoachIds = data["snoozeRequestedCoachIds"] as? [String] ?? []
                    let isRequestingSnoozeFromMe = self.currentUserId.map(requestedCoachIds.contains) ?? false
                    let snoozeRequestMessage = ActionMessage.snoozeRequestMessage(from: data, coachUID: self.currentUserId)
                    ReceivedNotes.record(peerId: traineeId, kind: .askForTime, note: snoozeRequestMessage)

                    // Update in-place without a full re-fetch.
                    if let idx = self.trainees.firstIndex(where: { $0.id == traineeId }) {
                        let existing = self.trainees[idx]
                        let newLockedByName = lockedByName ?? existing.lockedByName
                        if existing.traineeStatus != effectiveStatus
                            || existing.lockedByName != newLockedByName
                            || existing.isRequestingSnoozeFromMe != isRequestingSnoozeFromMe
                            || existing.snoozeRequestMessage != snoozeRequestMessage {
                            self.trainees[idx] = StatusCenterPerson(
                                id: existing.id,
                                name: existing.name,
                                profileImageURL: existing.profileImageURL,
                                isCoach: existing.isCoach,
                                isTrainee: existing.isTrainee,
                                traineeStatus: effectiveStatus,
                                streakDays: existing.streakDays,
                                timeLimitMinutes: existing.timeLimitMinutes,
                                pressureLevel: existing.pressureLevel,
                                lockedByName: newLockedByName,
                                isRequestingSnoozeFromMe: isRequestingSnoozeFromMe,
                                snoozeRequestMessage: snoozeRequestMessage
                            )
                        }
                    }
                }
            traineeListeners.append(listener)
        }
    }

    // MARK: - Lock / Release actions

    /// Calls a signed Cloud Run lock or unlock URL in-app (no Safari redirect).
    /// Refreshes trainee list on success.
    func performAction(url: URL, traineeId: String) async {
        isPerformingAction = true
        defer { isPerformingAction = false }
        errorMessage = nil

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 15
            let (_, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                errorMessage = "Action failed — please try again."
                return
            }
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Helpers

    private func fetchPeople(for uids: [String], mySettings: UserSettings) async throws -> [StatusCenterPerson] {
        // De-dupe and remove self
        guard let me = currentUserId else { return [] }
        let unique = Array(Set(uids)).filter { $0 != me }

        return try await withThrowingTaskGroup(of: StatusCenterPerson?.self) { group in
            for id in unique {
                group.addTask {
                    let user = try await self.usersRepo.fetchUser(by: id)
                    let settings = try await self.settingsRepo.fetchSettings(for: id)

                    let name = user?.name ?? "Unknown"
                    let profileURL = settings?.profileImageURL

                    let streakDays = StreakCalculator.daysSince(
                        start: settings?.startDailyStreakDate,
                        calendar: .current
                    )
                    let timeLimitMinutes = (settings?.thresholdHour ?? 0) * 60 + (settings?.thresholdMinutes ?? 0)
                    
                    let effectiveStatus: TraineeStatus?
                    if let settings, settings.isTracking == false {
                        effectiveStatus = .noStatus
                    } else {
                        effectiveStatus = settings?.traineeStatus
                    }

                    return StatusCenterPerson(
                        id: id,
                        name: name,
                        profileImageURL: profileURL,
                        isCoach: mySettings.coachIds.contains(id),
                        isTrainee: mySettings.traineeIds.contains(id),
                        traineeStatus: effectiveStatus,
                        streakDays: streakDays,
                        timeLimitMinutes: timeLimitMinutes,
                        pressureLevel: settings?.pressureLevel ?? .off,
                        lockedByName: settings?.lockedByName,
                        isRequestingSnoozeFromMe: (settings?.snoozeRequestedCoachIds ?? []).contains(me),
                        monitoredAppNames: settings?.monitoredAppNames ?? []
                    )
                }
            }
            return try await group.reduce(into: [StatusCenterPerson]()) { acc, maybe in
                if let p = maybe { acc.append(p) }
            }
        }
        .sorted { $0.name < $1.name }
    }

    private func resolvePhonesToUids(_ phones: [String]) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            firestoreService.fetchUsersByAnyPhoneNumbers(phoneNumbers: phones) { users in
                continuation.resume(returning: users.map(\.id))
            }
        }
    }
}



