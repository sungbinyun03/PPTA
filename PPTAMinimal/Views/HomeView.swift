//
//  HomeView.swift
//  PPTAMinimal
//
//  Created by Sungbin Yun on 3/1/25.
//

import SwiftUI
import Combine
import FamilyControls
import DeviceActivity
import FirebaseAuth

struct HomeView: View {
    @EnvironmentObject var viewModel: AuthViewModel
    @EnvironmentObject var statusCenter: StatusCenterViewModel
    @ObservedObject var userSettingsManager = UserSettingsManager.shared
    private let previewMode: Bool
    
    init(previewMode: Bool = false) {
        self.previewMode = previewMode
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProfileView(headerPart1: "Welcome Back, ", headerPart2: nil, subHeader: "Ready to lock in?")
                ScrollView {
                    VStack(spacing: 8) {
                        SetupCardView()
                        // Same gap above Peers as between the Peers row and Daily Feed.
                        TraineeCoachView()
                            .padding(.top, 24)
                        TodayFeedView()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 6)
                .refreshable {
                    await withCheckedContinuation { continuation in
                        UserSettingsManager.shared.loadSettings { loadedSettings in
                            DispatchQueue.main.async {
                                UserSettingsManager.shared.userSettings = loadedSettings
                                Task { @MainActor in
                                    await UserSettingsManager.shared.applyPendingStatusIfNeeded()
                                    continuation.resume()
                                }
                            }
                        }
                    }
                }
            }
        }
        /// Keeps Screen Time monitoring aligned with `userSettings` whenever it changes (Firestore load, Pressure / App Limits save, etc.). `onAppear` alone is not enough when Home stays under the stack after pushing Settings.
        .onReceive(userSettingsManager.$userSettings) { settings in
            guard !previewMode else { return }
            startAlwaysOnMonitoring(with: settings)
        }
        .onAppear {
            if previewMode {
                seedPreviewData()
            } else {
                // Apply the coach's latest lock/unlock command, so one whose push never arrived is
                // enforced from here rather than never. Also covers a sign-in mid-session, which
                // `scenePhase` doesn't see. Idempotent — the scenePhase hook calls the same thing on
                // every foreground.
                LockReconciler.shared.start()
                // 1. Load user settings from Firestore on launch
                UserSettingsManager.shared.loadSettings { loadedSettings in
                    DispatchQueue.main.async {
                        UserSettingsManager.shared.userSettings = loadedSettings
                        // Apply any pending status / streak updates that the
                        // DeviceActivity extension recorded while the app
                        // was not running.
                        Task { @MainActor in
                            print("HomeView.onAppear: applying pending extension updates (status)...")
                            async let avatar: Void = InitialsProfilePicView.prefetch([loadedSettings.profileImageURL])
                            await UserSettingsManager.shared.applyPendingStatusIfNeeded()
                            UserSettingsManager.shared.migrateFromHardcoreIfNeeded()
                            print("HomeView.onAppear: done applying pending extension updates.")
                            await avatar
                            LaunchGate.shared.markSettingsLoaded()
                        }
                    }
                }
            }
        }
    }
    
    // Status banners (Not Tracking, All Clear, Limits Exceeded, Apps Locked, Extra Time) were removed
    // 2026-12-25: SetupCardView covers App Limits not being set up, the ring on your profile picture
    // shows your status on every tab, and How It Works → What the Colors Mean explains it.

    private func seedPreviewData() {
        // Minimal fake user for AuthViewModel
        if viewModel.currentUser == nil {
            viewModel.currentUser = User(
                id: "preview-user",
                name: "Preview Name",
                email: "preview@example.com"
                // phoneNumber and fcmToken are optional; omit or set as needed
            )
        }

        // Seed settings to drive UI — order and labels per model definition
        UserSettingsManager.shared.userSettings = UserSettings(
            applications: .init(),              // FamilyActivitySelection()
            thresholdHour: 1,
            thresholdMinutes: 30,
            onboardingCompleted: true,
            peerCoaches: [
                .init(givenName: "Ada", familyName: "Lovelace", phoneNumber: "111", fcmToken: nil),
                .init(givenName: "Alan", familyName: "Turing", phoneNumber: "222", fcmToken: nil)
            ],
            coaches: [],
            trainees: []
            // startDailyStreakDate: nil // optional
        )

    }

    
    private func startAlwaysOnMonitoring(with settings: UserSettings) {
        let monitoringKey = "isMonitoringActive"
        // Cross-check the persisted flag against the actual running activities so that
        // a device restart or OS-level suspension doesn't permanently block restarts.
        let flagSaysActive = UserDefaults.standard.bool(forKey: monitoringKey)
        let systemSaysActive = DeviceActivityCenter().activities
            .contains(DeviceActivityManager.dailyActivityName)
        let alreadyActive = flagSaysActive && systemSaysActive

        // If the user is not tracking (e.g. pressure level Off), ensure monitoring is not running.
        // Off means nothing stays armed, so this tears down any grace period too. Unconditional
        // because a grace period can outlive the daily activity — gating on `systemSaysActive`
        // would leave it armed after switching to Off. Stopping is idempotent.
        // Only on settings that are actually this user's. At cold launch `userSettings` is the unloaded
        // default (pressure Off) until Firestore answers (and again if that fetch fails), and acting on it
        // would tear down a running day's monitoring — and a running grace window — on every launch.
        // Loaded settings carry the user's uid as `id` (`@DocumentID`).
        let settingsLoaded = settings.id != nil && settings.id == Auth.auth().currentUser?.uid
        if settings.isTracking == false {
            guard settingsLoaded else {
                print("Settings not loaded yet; leaving monitoring untouched.")
                return
            }
            DeviceActivityManager.shared.stopAllMonitoring()
            // Stopping leaves a raised shield up with nothing armed to lower it; lift it, a coach
            // lock included (Off is the emergency exit), and tell that coach's sheet.
            if let ended = DeviceActivityManager.shared.liftUserClearableShield() {
                Task { await LockReconciler.shared.ackLockEnded(ended, reason: .pressureOff) }
            }
            UserDefaults.standard.set(false, forKey: monitoringKey)
            print("Tracking disabled; monitoring is not running.")
            return
        }

        if alreadyActive {
//            NotificationManager.shared.sendNotification(
//               title: "Monitoring already active",
//               body: "Test",
//               isLock: true
//            )
            print("Monitoring is already active, skipping re-start.")
            return
        }
        print("Loaded apps:", UserSettingsManager.shared.userSettings.applications.applicationTokens)
        print("Threshold:", settings.thresholdHour, settings.thresholdMinutes)
        // Otherwise, start fresh. The ring is the plain full-day figure, so a relaunch / OS re-arm
        // here never changes it; `DeviceActivityManager.markRingReset` only refreshes the report query.
        DeviceActivityManager.shared.startDeviceActivityMonitoring(
            appTokens: settings.applications,
            hour: settings.thresholdHour,
            minute: settings.thresholdMinutes
        ) { result in
            switch result {
            case .success:
                print("Always-on monitoring started successfully.")
                UserDefaults.standard.set(true, forKey: monitoringKey)
            case .failure(let error):
                print("Error starting monitoring: \(error)")
            }
        }
    }
}

// Allows for preview by disabling or replacing all the iPhone-only functionality
struct HomeView_Previews: PreviewProvider {
    static var previews: some View {
        let auth = AuthViewModel()
        auth.currentUser = User(
            id: "preview-user",
            name: "Preview Name",
            email: "preview@example.com"
        )
        
        return HomeView(previewMode: true)
            .environmentObject(auth)
            .environmentObject(StatusCenterViewModel())
    }
}
