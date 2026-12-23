//
//  PPTAMinimalApp.swift
//  PPTAMinimal
//
//  Created by Sungbin Yun on 1/12/25.
//

import SwiftUI
import Firebase
import GoogleSignIn
import FirebaseAuth
import FirebaseMessaging


class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    func application(_ application: UIApplication,
                       didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
          FirebaseApp.configure()
          // Register for APNs unconditionally — required for Firebase Phone Auth silent
          // push verification regardless of whether the user grants notification permission.
          UIApplication.shared.registerForRemoteNotifications()
          // Quiet (provisional) notifications for anyone never asked: no prompt, and the lock
          // extension runs, so a coach's lock applies while PPTA is closed. iOS's real prompt is
          // shown only from `PermissionsView`, after it explains why (Permissions.swift).
          PermissionsMonitor.requestQuietIfNotAsked()
          UNUserNotificationCenter.current().delegate = self
          Messaging.messaging().delegate = self
          return true
      }
    
    func application(_ app: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        
        if Auth.auth().canHandle(url) {
            return true
        }
        
        if GIDSignIn.sharedInstance.handle(url) {
            return true
        }
        return false
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data){
        #if DEBUG
        Auth.auth().setAPNSToken(deviceToken, type: .sandbox)
        Messaging.messaging().apnsToken = deviceToken
        #else
        Auth.auth().setAPNSToken(deviceToken, type: .prod)
        Messaging.messaging().apnsToken = deviceToken
        #endif
        print("🟢 APNs token registered")
        print("@@ TOKEN RECEIVED: \(deviceToken.map { String(format: "%02x", $0)}.joined())")
    }
    
    /// Whether the push has an APNs alert, i.e. iOS shows the banner itself and the handler must
    /// not post a local one on top.
    private static func carriesAlert(_ notification: [AnyHashable: Any]) -> Bool {
        (notification["aps"] as? [String: Any])?["alert"] != nil
    }

    /// A person's full name (first and last) from a push payload, for notification titles and request
    /// bodies. `fallback` when absent or blank.
    private static func fullName(_ value: Any?, fallback: String) -> String {
        let name = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? fallback : name
    }

    /// Runs `work`, then calls `completionHandler(.newData)`. The call is what tells iOS it may
    /// suspend the app, so it has to come after the handler's Firestore and `statusUpdate` writes,
    /// or they can be left in flight. A background task plus a cap keep a stalled network from
    /// burning the wake budget (or getting the app killed) — at the cap we finish regardless.
    private static func finishWork(
        then completionHandler: @escaping (UIBackgroundFetchResult) -> Void,
        _ work: @escaping @MainActor () async -> Void
    ) {
        let app = UIApplication.shared
        var bgTask = UIBackgroundTaskIdentifier.invalid
        bgTask = app.beginBackgroundTask(withName: "remoteLockWork") {
            app.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
        // Whichever of `work` and the cap finishes first completes. Unstructured tasks rather
        // than a task group: a group would still wait on `work` after the cap fired.
        var finished = false
        let finish = { @MainActor in
            guard !finished else { return }
            finished = true
            completionHandler(.newData)
            if bgTask != .invalid {
                app.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }
        Task { @MainActor in
            await work()
            finish()
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            finish()
        }
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification notification: [AnyHashable : Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void){
        print("@@@ Received Remote Notification: \(notification)")
        if Auth.auth().canHandleNotification(notification){
            completionHandler(.noData)
            return
        }
        ReceivedNotes.record(fromPush: notification)
        // Every server push carries this user's app icon total (badge.js); a silent one can only set
        // it from here.
        if let badge = AppBadge.count(fromPush: notification) {
            AppBadge.set(badge)
        }
        if
            let type = notification["type"] as? String, type == "unlock",
            notification["by"] as? String != nil
        {
            // Prefer resolved display name; fall back to UID if server didn't include it.
            let coachName = (notification["byName"] as? String)?.firstNameOnly ?? "Your Peer"
            print("!!!! Unlock notification received. Coach: \(coachName)")
            let pushShowsBanner = Self.carriesAlert(notification)
            Self.finishWork(then: completionHandler) {
                await LockReconciler.shared.applyPush(notification, pushShowsBanner: pushShowsBanner)
            }
            return
        }

        if
            let type = notification["type"] as? String, type == "lock",
            notification["by"] as? String != nil
        {
            let coachName = (notification["byName"] as? String)?.firstNameOnly ?? "Your Peer"
            print("!!!! Lock notification received. Coach: \(coachName)")
            let pushShowsBanner = Self.carriesAlert(notification)
            Self.finishWork(then: completionHandler) {
                await LockReconciler.shared.applyPush(notification, pushShowsBanner: pushShowsBanner)
            }
            return
        }
        
        if
            let type = notification["type"] as? String, type == "traineeStatus",
            let status = notification["status"] as? String
        {
            // Title = the trainee's full name; the body says what happened. Same copy as
            // `traineeStatusCopy` in statusupdate.js.
            let traineeName = Self.fullName(notification["traineeName"], fallback: "Your Peer")
            let cause = notification["cause"] as? String
            let byUID = notification["by"] as? String
            let byName = (notification["byName"] as? String)?.firstNameOnly ?? "A Peer"
            // The fan-out reaches every coach, including the one who acted. Show them "You…".
            let actedBySelf = byUID != nil && byUID == Auth.auth().currentUser?.uid
            let actor = actedBySelf ? "You" : byName
            // The limit hit, spelled out as Screen Time writes durations ("1 hr 15 min", "45 min",
            // "2 hr"); left out when the server didn't send one.
            let hit: String = {
                guard let total = (notification["limitMinutes"] as? String).flatMap(Int.init), total > 0 else { return "Hit their time limit." }
                let hours = total / 60, minutes = total % 60
                let limit = hours == 0 ? "\(minutes) min" : minutes == 0 ? "\(hours) hr" : "\(hours) hr \(minutes) min"
                return "Hit their \(limit) limit."
            }()

            // `nil` → no notification (allClear is the silent daily reset — the coach's views
            // refresh from Firestore).
            let body: String? = {
                switch status {
                case TraineeStatus.attentionNeeded.rawValue:
                    return "\(hit) Go ahead and cut them off! 👀"
                case TraineeStatus.cutOff.rawValue:
                    switch cause {
                    case LockCause.hardcoreLimit.rawValue: // legacy: a trainee on an older build
                        return "\(hit) They're on Hardcore, so their apps locked themselves. 🔒"
                    case LockCause.coach.rawValue:
                        return "\(actor) cut off their apps. 🔒"
                    case LockCause.snoozeEnded.rawValue:
                        return "Their 10 minutes ran out, so they're locked again. 🔒"
                    default:
                        return "Their apps are now locked. 🔒"
                    }
                case TraineeStatus.snoozedLock.rawValue:
                    return "\(actor) gave them 10 minutes. ⏳"
                case TraineeStatus.allClear.rawValue:
                    return nil
                default:
                    return "Has a status update."
                }
            }()
            let content = body.map { (title: traineeName, body: $0) }
            // A server alert is shown by iOS itself (even when the app is closed); the local copy
            // above is only the fallback for a silent push from a server that predates alerts.
            if let content, !Self.carriesAlert(notification) {
                NotificationManager.shared.sendNotification(title: content.title, body: content.body)
            }
            completionHandler(.newData)
            return
        }

        if let type = notification["type"] as? String, type == "traineeReinstalled" {
            // A trainee deleted PPTA and reinstalled it (detected via a Keychain marker that
            // survives uninstall while the app sandbox is wiped). Surface it to their coaches.
            // The server's alert push carries the copy (kept neutral: it states the reinstall, not
            // whether they were locked when they left). The local copy is only the fallback for a
            // silent push from a server that predates alerts.
            if !Self.carriesAlert(notification) {
                NotificationManager.shared.sendNotification(
                    title: Self.fullName(notification["traineeName"], fallback: "Your Peer"),
                    body: "Deleted and reinstalled PPTA. Might want to check if they're cheating 🤨"
                )
            }
            completionHandler(.newData)
            return
        }

        if let type = notification["type"] as? String, type == "roleRequestReceived" {
            if !Self.carriesAlert(notification) {
                let name = Self.fullName(notification["requesterName"], fallback: "Someone")
                NotificationManager.shared.sendNotification(
                    title: "Peer Request",
                    body: "\(name) wants to be your Peer. 🤝"
                )
            }
            completionHandler(.newData)
            return
        }

        // Silent: someone unfriended this user or ended a coach/trainee relationship. No alert —
        // just reload settings so the stale entry disappears from their coach/trainee lists.
        if let type = notification["type"] as? String, type == "relationshipsChanged" {
            UserSettingsManager.shared.loadSettings { loadedSettings in
                DispatchQueue.main.async {
                    UserSettingsManager.shared.userSettings = loadedSettings
                    completionHandler(.newData)
                }
            }
            return
        }

        if let type = notification["type"] as? String, type == "friendRequestReceived" {
            // Server alert push (role-requests `sendFriendRequest`). The local copy is only the
            // fallback while that service's ALERT_PUSH is off.
            if !Self.carriesAlert(notification) {
                let name = Self.fullName(notification["requesterName"], fallback: "Someone")
                NotificationManager.shared.sendNotification(
                    title: "Friend Request",
                    body: "\(name) sent you a Friend request. 👋"
                )
            }
            completionHandler(.newData)
            return
        }

        if let type = notification["type"] as? String, type == "friendRequestAccepted" {
            if !Self.carriesAlert(notification) {
                let name = Self.fullName(notification["acceptorName"], fallback: "Your Friend")
                NotificationManager.shared.sendNotification(
                    title: "Friend Request",
                    body: "\(name) accepted your Friend request! 🎉"
                )
            }
            completionHandler(.newData)
            return
        }

        if let type = notification["type"] as? String, type == "roleRequestAccepted" {
            if !Self.carriesAlert(notification) {
                let name = Self.fullName(notification["acceptorName"], fallback: "Your Friend")
                NotificationManager.shared.sendNotification(
                    title: "Peer Request",
                    body: "\(name) accepted your Peer request! 🎉"
                )
            }
            completionHandler(.newData)
            return
        }

        completionHandler(.noData)
    }
    
    /// Called when a local notification fires while the app is in the foreground.
    /// We use this to sync any pending status the DeviceActivity extension wrote
    /// (e.g. grace period expired while the user was already looking at HomeView).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // An ask for more time doesn't wake the app or the NSE; this is where it lands while open.
        ReceivedNotes.record(fromPush: notification.request.content.userInfo)
        TodayFeed.record(notification.request, at: notification.date)
        Task { @MainActor in
            await UserSettingsManager.shared.applyPendingStatusIfNeeded()
        }
        completionHandler([.banner, .sound])
    }

    /// Called when the user taps a notification (including the cold-launch tap).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        ReceivedNotes.record(fromPush: response.notification.request.content.userInfo)
        TodayFeed.record(response.notification.request, at: response.notification.date)
        let type = response.notification.request.content.userInfo["type"] as? String
        if type == ShieldHandoff.requestMoreTimeType {
            Task { @MainActor in
                NotificationManager.shared.requestCoachesPopover()
            }
        }
        completionHandler()
    }

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
            guard let token = fcmToken else { return }
            print("FCM Token: \(token)")
            // Store token in Firestore
            Task {
                await AuthViewModel.shared.updateFCMToken(token)
            }
        }
    
}

@main
struct PPTAMinimalApp: App {
    // Link our AppDelegate to SwiftUI
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var viewModel = AuthViewModel.shared
    @StateObject private var launchGate = LaunchGate.shared
    @StateObject private var versionGate = AppVersionGate.shared
    @Environment(\.scenePhase) private var scenePhase
    
    /// Onboarding completion is stored per user (by uid) so a new account on the same device sees onboarding.
    private var onboardingComplete: Bool {
        guard let uid = viewModel.userSession?.uid else { return false }
        let key = "onboardingComplete_\(uid)"
        if UserDefaults.standard.bool(forKey: key) { return true }
        // One-time migration: move old device-wide key to this user, then remove it so other accounts get onboarding.
        if UserDefaults.standard.bool(forKey: "onboardingComplete") {
            UserDefaults.standard.set(true, forKey: key)
            UserDefaults.standard.removeObject(forKey: "onboardingComplete")
            return true
        }
        return false
    }
    
    var body: some Scene {
        WindowGroup {
            rootView
                // Cold launch only (see `LaunchGate`): covers Home while its first data loads.
                .overlay {
                    if launchGate.isVisible {
                        LaunchFacadeView()
                            .environmentObject(viewModel)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: launchGate.isVisible)
                // Forced update (`AppVersionGate`): above everything, signed in or not.
                .overlay {
                    if versionGate.updateRequired {
                        UpdateRequiredView()
                    } else if let announcement = versionGate.announcement, !launchGate.isVisible {
                        // Announcement from config/app, once per id (`AppVersionGate`).
                        AnnouncementOverlay(announcement: announcement) {
                            withAnimation(.easeOut(duration: 0.2)) { versionGate.dismissAnnouncement() }
                        }
                        .zIndex(1000)
                    }
                }
                .task { await versionGate.check() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Detached unconditionally — a sign-out clears `userSession`, and gating on it would
            // leave a listener attached to the previous user's document.
            if newPhase == .background {
                LockReconciler.shared.stop()
                return
            }
            if newPhase == .active { Task { await versionGate.check() } }
            guard newPhase == .active, viewModel.userSession != nil else { return }
            Task { @MainActor in
                // First, and not awaited behind the rest: a coach lock whose push was dropped is
                // unenforced until this runs, and its first server snapshot is what applies it.
                LockReconciler.shared.start()
                await UserSettingsManager.shared.applyPendingStatusIfNeeded()
                // Names accrue in the App Group whenever a shield is drawn, which can be
                // long after the user's last save.
                UserSettingsManager.shared.refreshSharedAppStatsIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var rootView: some View {
        if viewModel.userSession == nil {
            NavigationView {
                LoginView()
                    .environmentObject(viewModel)
            }
        } else if viewModel.isOnboardingComplete {
            TabNavigator()
                .environmentObject(viewModel)
        } else {
            OnboardingContainerView()
                .environmentObject(viewModel)
        }
    }
}
