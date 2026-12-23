//
//  AppVersionGate.swift
//  PPTAMinimal
//
//  Forced update. Firestore `config/app.minimumBuild` (an Int, set by hand in the console) names the
//  oldest build that may run; an older build shows `UpdateRequiredView` over everything until it is
//  updated. Read at launch and whenever PPTA comes to the front.
//
//  Fails open on purpose: no doc, no field, an offline launch or a read error all allow the app, so a
//  bad read can never lock everyone out. First shipped in build 6 (2026-11-22, peers); builds before
//  it don't have this check and are expired in TestFlight instead.
//
//  The same doc carries an optional `announcement` map (id, title, body, button?, url?, minBuild?,
//  maxBuild?), set by hand in the console: shown once per `id` per phone as an app alert, with a
//  second button that opens `url` when `button` and a valid http(s) `url` are both set. Missing or
//  malformed = nothing shown. See docs/design/features/announcements.md.
//

import FirebaseFirestore
import SwiftUI

@MainActor
final class AppVersionGate: ObservableObject {
    static let shared = AppVersionGate()
    @Published private(set) var updateRequired = false
    /// The announcement to show now, or nil. Cleared by `dismissAnnouncement()`.
    @Published private(set) var announcement: Announcement?

    struct Announcement: Equatable {
        let id: String
        let title: String
        let body: String
        let button: String?
        let url: URL?
        let minBuild: Int?
        let maxBuild: Int?
    }

    private static let seenKey = "announcementSeenIds"

    private init() {}

    /// This build's number (`CFBundleVersion`, e.g. "6").
    static var currentBuild: Int? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init)
    }

    /// Pure, for tests. Unknown on either side means allowed.
    nonisolated static func isUpdateRequired(currentBuild: Int?, minimumBuild: Int?) -> Bool {
        guard let currentBuild, let minimumBuild else { return false }
        return currentBuild < minimumBuild
    }

    func check() async {
        do {
            let snap = try await Firestore.firestore().collection("config").document("app").getDocument(source: .server)
            let minimum = snap.get("minimumBuild") as? Int
            updateRequired = Self.isUpdateRequired(currentBuild: Self.currentBuild, minimumBuild: minimum)

            let parsed = (snap.get("announcement") as? [String: Any]).flatMap(Self.parseAnnouncement)
            let next = Self.shouldShow(parsed, currentBuild: Self.currentBuild, seenIds: Self.seenIds) ? parsed : nil
            if announcement != next { announcement = next }
        } catch {
            print("AppVersionGate: check failed (allowing): \(error)")
        }
    }

    // MARK: - Announcements

    /// Marks the current announcement seen on this phone so it never shows again.
    func dismissAnnouncement() {
        guard let id = announcement?.id else { return }
        var seen = Self.seenIds
        seen.insert(id)
        UserDefaults.standard.set(Array(seen), forKey: Self.seenKey)
        announcement = nil
    }

    private static var seenIds: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
    }

    /// Pure, for tests. Needs a non-empty id, title and body. The link button needs both `button`
    /// and an http(s) `url`; otherwise it's dropped and the alert is OK-only.
    nonisolated static func parseAnnouncement(_ data: [String: Any]) -> Announcement? {
        func text(_ key: String) -> String? {
            let value = (data[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        guard let id = text("id"), let title = text("title"), let body = text("body") else { return nil }
        let url = text("url").flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        let button = url == nil ? nil : text("button")
        return Announcement(id: id, title: title, body: body, button: button, url: button == nil ? nil : url,
                            minBuild: data["minBuild"] as? Int, maxBuild: data["maxBuild"] as? Int)
    }

    /// Pure, for tests. Not seen yet, and this build is inside minBuild...maxBuild (either may be
    /// missing). An unknown build only sees announcements with no range.
    nonisolated static func shouldShow(_ a: Announcement?, currentBuild: Int?, seenIds: Set<String>) -> Bool {
        guard let a, !seenIds.contains(a.id) else { return false }
        if a.minBuild == nil && a.maxBuild == nil { return true }
        guard let currentBuild else { return false }
        if let min = a.minBuild, currentBuild < min { return false }
        if let max = a.maxBuild, currentBuild > max { return false }
        return true
    }
}

/// An announcement from `config/app`: OK alone, or OK plus a button that opens its link.
struct AnnouncementOverlay: View {
    let announcement: AppVersionGate.Announcement
    let onDismiss: () -> Void

    var body: some View {
        if let button = announcement.button, let url = announcement.url {
            AppConfirmAlert(
                title: announcement.title, message: announcement.body,
                confirmTitle: button, cancelTitle: "OK",
                onConfirm: { UIApplication.shared.open(url); onDismiss() },
                onCancel: onDismiss
            )
        } else {
            AppAlert(title: announcement.title, message: announcement.body, buttonTitle: "OK", onDismiss: onDismiss)
        }
    }
}

/// Covers the whole app; there is no way past it except updating.
struct UpdateRequiredView: View {
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "arrow.down.app.fill")
                .font(.system(size: 56))
                .foregroundColor(Color("primaryColor"))
            Text("Update required")
                .font(.custom("BambiBold", size: 30))
                .foregroundColor(.primary)
            Text("This version of PPTA is no longer supported. Update through TestFlight to keep using it.")
                .font(.custom("Satoshi-Variable", size: 16))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)
            Spacer()
            Button(action: openUpdate) {
                Text("Update")
                    .font(.custom("Satoshi-Variable", size: 17))
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color("primaryButtonColor")))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    /// TestFlight while PPTA is in beta (switch to the App Store link at launch).
    private func openUpdate() {
        let testFlight = URL(string: "itms-beta://")!
        UIApplication.shared.open(testFlight) { opened in
            if !opened, let web = URL(string: "https://testflight.apple.com/") {
                UIApplication.shared.open(web)
            }
        }
    }
}

#Preview { UpdateRequiredView() }
