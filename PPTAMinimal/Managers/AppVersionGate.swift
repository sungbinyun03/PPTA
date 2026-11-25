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

import FirebaseFirestore
import SwiftUI

@MainActor
final class AppVersionGate: ObservableObject {
    static let shared = AppVersionGate()
    @Published private(set) var updateRequired = false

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
        } catch {
            print("AppVersionGate: check failed (allowing): \(error)")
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
            Text("This version of PPTA is no longer supported. Update to keep using it.")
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
