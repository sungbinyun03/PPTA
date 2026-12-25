//
//  StatusColorsView.swift
//  PPTAMinimal
//
//  Second page of How It Works (onboarding step after `HowItWorksView`, and pushed from it when
//  opened from Settings): what each ring colour means. The same ring sits on your profile picture
//  and on every Peer's circle, so learning it once reads the whole app.
//

import SwiftUI

/// One row per status, in the order a day usually goes. Shared with the Screen Time tab's info
/// popover copy (`PPTAReport/TotalActivityView.swift` keeps its own copy, since the report extension
/// is a separate target; keep them in step).
enum StatusColorGuide {
    struct Entry: Identifiable {
        let status: TraineeStatus
        let title: String
        let detail: String
        var id: String { title }
    }

    static let entries: [Entry] = [
        Entry(status: .allClear,
              title: "Green: All clear",
              detail: "Within your daily time limit."),
        Entry(status: .attentionNeeded,
              title: "Red: Over your limit",
              detail: "Your Peers are notified and can lock your apps."),
        Entry(status: .cutOff,
              title: "Grey: Locked",
              detail: "Your apps are locked. Ask a Peer for 10 more minutes."),
        Entry(status: .snoozedLock,
              title: "Blue: Extra time",
              detail: "A Peer gave you 10 minutes. Your apps lock again when it runs out."),
    ]
}

struct StatusColorsView: View {
    @ObservedObject var coordinator: OnboardingCoordinator
    /// True when pushed from Settings → How It Works: no button, Back is the way out.
    var standalone: Bool = false

    var body: some View {
        OnboardingScaffold(
            coordinator: coordinator,
            title: "What the Colors Mean",
            message: "The ring around your picture, and around each Peer's, shows where you stand today.",
            primaryTitle: standalone ? nil : "Next",
            onPrimary: { coordinator.advance() }
        ) {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(StatusColorGuide.entries) { entry in
                    row(entry)
                }
                Text("No ring means App Limits are off, so there's nothing to show.")
                    .font(.custom("Satoshi-Variable", size: 14))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 32)
        }
    }

    private func row(_ entry: StatusColorGuide.Entry) -> some View {
        HStack(alignment: .center, spacing: 16) {
            // Drawn like the real ring so it's recognisable later.
            Circle()
                .stroke(entry.status.ringColor ?? .clear, lineWidth: 6)
                .frame(width: 34, height: 34)
                .padding(3)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.custom("Satoshi-Variable", size: 17))
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                Text(entry.detail)
                    .font(.custom("Satoshi-Variable", size: 14))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("What the Colors Mean") {
    StatusColorsView(coordinator: OnboardingCoordinator())
}
