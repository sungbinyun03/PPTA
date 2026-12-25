//
//  TraineeCoachView.swift
//  PPTAMinimal
//
//  Created by Damien Koh on 29/9/25.
//

//  Home's **Peers** row (2026-11-22: coaches and trainees became peers; docs/design/features/peers.md).
//  One avatar per peer carries both signals: the ring is the peer's own status (orange = hit their
//  limit, tap to lock), and the lock badge / halo is what that peer did to *you* (locked you, gave you
//  extra time). Internally a peer is still a coach + trainee (`StatusCenterViewModel`).

import SwiftUI

struct TraineeCoachView: View {
    @EnvironmentObject private var viewModel: StatusCenterViewModel
    @State private var selectedPerson: StatusCenterPerson? = nil
    @State private var showNoPeersInfo = false
    @State private var showAttentionInfo = false
    @State private var showAskCoachInfo = false
    /// A shield-notification handoff to the hand-hint popover (limit lock) is on its way.
    @State private var askCoachWins = false
    /// A shield-notification handoff to the lock tooltip of the coach holding my lock: forces it open
    /// (note or fallback sentence, dismissed before or not) until it is closed.
    @State private var handoffLock: (coachId: String, key: String)?
    @ObservedObject private var notifications = NotificationManager.shared

    private var snoozeBlue: Color { TraineeStatus.snoozedLock.ringColor ?? .blue }

    /// Left→right: needs attention (hit their limit, or locked and asking me for more time), then the
    /// peer who locked me, then cut off, extra time, all clear, not set up. Stable within a group
    /// (enumerated offset breaks ties), so the view model's order is kept.
    private var sortedPeers: [StatusCenterPerson] {
        PeerOrder.sorted(viewModel.peers, lockedMeId: lockHolderId)
    }

    /// The coach who locked me, while that lock is on.
    private var lockHolderId: String? {
        viewModel.coaches.first { viewModel.coachActions[$0.id]?.lock == .active }?.id
    }

    /// A coach lock is on (the hand hint is for a lock with no coach badge, e.g. extra time ran out).
    private var coachLockActive: Bool {
        viewModel.coachActions.values.contains { $0.lock == .active }
    }

    /// The only tooltip that opens by itself: the shield-notification handoff to the lock badge of the
    /// Peer holding my lock (tapping the notification asked for it). Notes never pop open on their own
    /// (2026-12-20); they're behind the badges and on the Peer's profile.
    private var lockTooltipKey: (coachId: String, key: String)? {
        if let handoffLock, handoffLock.coachId == lockHolderId { return handoffLock }
        return nil
    }

    private func tooltipDismissed(_ key: String) {
        if handoffLock?.key == key { handoffLock = nil }
    }

    private func presentAskCoachInfoIfRequested() {
        guard notifications.coachesPopoverRequestedAt != nil, viewModel.isCurrentUserCutOff else { return }
        // Coach lock vs limit lock isn't known until the own-settings snapshot lands (re-runs then).
        guard viewModel.hasOwnSettingsSnapshot else { return }
        // A coach lock is on but that coach isn't loaded yet: wait (re-runs when the coaches arrive).
        if coachLockActive && lockHolderId == nil { return }
        guard notifications.consumeCoachesPopoverRequest() else { return }
        // Coach lock: open that coach's lock tooltip (the circle waits for the launch gate and the
        // transition itself, like any default-open one).
        if let holder = lockHolderId {
            handoffLock = (holder, "lock|handoff|\(UUID().uuidString)")
            return
        }
        // Limit lock: the hand hint.
        askCoachWins = true
        // The launch facade covers Home on a cold start; a popover presented under it is lost, so
        // wait for it to go. Consumed above, so the 15s window only has to cover reaching here.
        // Short delay: a popover presented mid tab/launch transition is dropped.
        Task { @MainActor in
            await LaunchGate.shared.waitUntilDismissed()
            try? await Task.sleep(nanoseconds: 600_000_000)
            showAskCoachInfo = true
            askCoachWins = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Peers")
                    .font(.custom("SatoshiVariable-Bold_Light", size: 20))
                if viewModel.peers.isEmpty {
                    infoButton(isPresented: $showNoPeersInfo,
                               "Add a Friend, then open their profile and tap Add as Peer. Peers hold each other accountable.")
                } else if viewModel.peers.contains(where: { $0.traineeStatus == .attentionNeeded }) {
                    infoButton(isPresented: $showAttentionInfo,
                               "A Peer hit their Screen Time limit (red ring). Open their profile and lock them!")
                }
                // Cut off with no peer's lock (extra time ran out, so no lock badge to tap): nudge them to
                // ask a peer for more time — shown even with no peers (beside the "add a peer" warning),
                // where it points them to get one. A peer's lock explains itself via its badge.
                if viewModel.isCurrentUserCutOff && !coachLockActive {
                    Button { showAskCoachInfo = true } label: {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 21, height: 21)
                            .background(Circle().fill(snoozeBlue))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showAskCoachInfo, arrowEdge: .bottom) {
                        popoverText("Open a Peer's profile and tap Ask for 10 Min.")
                    }
                }
            }
            .padding(.horizontal, 35)
            // Shield-notification tap: open the ask-a-peer popover. Runs on appear (cold launch,
            // flag set before this view existed), on a new request (warm), and when the cut-off
            // state arrives (the button only exists while cut off, and that loads async on launch).
            .onAppear { presentAskCoachInfoIfRequested() }
            .onReceive(notifications.$coachesPopoverRequestedAt) { _ in presentAskCoachInfoIfRequested() }
            .onChange(of: viewModel.isCurrentUserCutOff) { _, _ in presentAskCoachInfoIfRequested() }
            .onChange(of: viewModel.coaches.map(\.id)) { _, _ in presentAskCoachInfoIfRequested() }
            .onChange(of: viewModel.hasOwnSettingsSnapshot) { _, _ in presentAskCoachInfoIfRequested() }
            ScrollView(.horizontal) {
                HStack(spacing: 40) {
                    ForEach(sortedPeers) { peer in
                        let status = peer.traineeStatus ?? .noStatus
                        let action = viewModel.coachActions[peer.id]
                        let first = peer.name.firstNameOnly
                        // Badge tooltips show this Peer's most recent note today, whichever action it came with.
                        let latest = viewModel.latestNote(from: peer.id)
                        Button {
                            selectedPerson = peer
                        } label: {
                            TraineeCircleView(
                                status: status,
                                name: peer.name,
                                profilePicUrl: peer.profileImageURL?.absoluteString,
                                showSetupWarning: status == .noStatus || peer.timeLimitMinutes == 0,
                                showSnoozeRequest: status == .cutOff && peer.isRequestingSnoozeFromMe,
                                lockBadge: action?.lock,
                                lockTooltip: action?.tooltip(coachFirstName: first).map { latest.map(ActionMessage.quoted) ?? $0 },
                                halo: action?.halo ?? false,
                                haloTooltip: action?.haloTooltip(coachFirstName: first).map { latest.map(ActionMessage.quoted) ?? $0 },
                                snoozeRequestNote: status == .cutOff ? (latest ?? peer.snoozeRequestMessage) : nil,
                                autoOpenKey: autoOpenKey(for: peer.id),
                                onAutoOpenDismiss: tooltipDismissed
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 35)
                // The status ring draws ~12pt outside each circle's frame, so the top needs more
                // than the Daily Feed's 10pt header gap to look the same.
                .padding(.top, 24)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
        }
        .task { await viewModel.refresh() }
        // The sheet can end the relationship (unfriend, remove as peer), so re-read
        // the circles on dismiss instead of waiting for `.task` to run again on next appear.
        .sheet(item: $selectedPerson, onDismiss: { Task { await viewModel.refresh() } }) { person in
            FriendProfileSheetView(otherUserId: person.id, snapshot: person.profileSnapshot,
                                   receivedNotes: viewModel.todaysNotes(from: person.id))
        }
    }

    /// Only the shield handoff opens a tooltip by itself (see `lockTooltipKey`).
    private func autoOpenKey(for id: String) -> String? {
        lockTooltipKey?.coachId == id ? lockTooltipKey?.key : nil
    }

    private func infoButton(isPresented: Binding<Bool>, _ text: String) -> some View {
        Button { isPresented.wrappedValue = true } label: {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(.orange)
        }
        .buttonStyle(.plain)
        .popover(isPresented: isPresented, arrowEdge: .bottom) { popoverText(text) }
    }

    private func popoverText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(width: 260)
            .presentationCompactAdaptation(.popover)
    }
}

/// Order of the Peers row. Pure, for tests.
enum PeerOrder {
    static func rank(_ p: StatusCenterPerson, lockedMeId: String?) -> Int {
        switch p.traineeStatus ?? .noStatus {
        case .attentionNeeded: return 0
        case .cutOff where p.isRequestingSnoozeFromMe: return 1
        default: break
        }
        if p.id == lockedMeId { return 2 }
        switch p.traineeStatus ?? .noStatus {
        case .cutOff: return 3
        case .snoozedLock: return 4
        case .allClear: return 5
        case .noStatus, .attentionNeeded: return 6
        }
    }

    static func sorted(_ peers: [StatusCenterPerson], lockedMeId: String?) -> [StatusCenterPerson] {
        peers.enumerated()
            .sorted { (rank($0.element, lockedMeId: lockedMeId), $0.offset) < (rank($1.element, lockedMeId: lockedMeId), $1.offset) }
            .map(\.element)
    }
}

#Preview {
    TraineeCoachView()
        .environmentObject(StatusCenterViewModel())
}
