//
//  ScreenTimeView.swift
//  PPTAMinimal
//
//  The Screen Time tab (between Home and Friends): today's full breakdown, the ring and the list of
//  tracked apps, with the Commitment Streak above it. Replaced the Daily Screen Time card on Home
//  (2026-12-25). The report itself is `ReportView` (the "Total Activity" DeviceActivityReport).
//

import SwiftUI

struct ScreenTimeView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProfileView(headerPart1: "", headerPart2: "Screen Time", subHeader: "Your tracked apps today")
                ReportView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

#Preview {
    ScreenTimeView()
        .environmentObject(AuthViewModel())
}
