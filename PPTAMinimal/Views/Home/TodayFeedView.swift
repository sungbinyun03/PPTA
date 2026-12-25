//
//  TodayFeedView.swift
//  PPTAMinimal
//
//  The Daily Feed on Home, under the Peers row: every notification this phone showed today, newest
//  first, with its note when it had one (it's in the body, in quotes). Stored on the phone
//  (`TodayFeed`), so it clears at midnight; each row can be dismissed with its small x. With
//  notifications off nothing arrives to be saved, so the feed shows only a card asking the user to
//  turn them on (quiet counts as on), never stale rows.
//

import SwiftUI
import UserNotifications

struct TodayFeedView: View {
    @State private var items: [TodayFeed.Item] = []
    @State private var showAll = false
    @ObservedObject private var permissions = PermissionsMonitor.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Shown before "Show all".
    private let collapsedCount = 5
    private let primaryColor = Color("primaryColor")

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Daily Feed")
                .font(.custom("SatoshiVariable-Bold_Light", size: 20))
                .padding(.horizontal, 35)

            if !permissions.notifications.locksWorkWhileClosed {
                // One or the other: with notifications off the feed can't be complete, so no rows.
                notificationsOffCard
            } else if items.isEmpty {
                Text("Nothing yet today.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 35)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider().padding(.leading, 16)
                        }
                        row(item)
                    }
                    if items.count > collapsedCount {
                        Divider()
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showAll.toggle() }
                        } label: {
                            Text(showAll ? "Show less" : "Show all (\(items.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(primaryColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(primaryColor.opacity(0.1)))
                .padding(.horizontal, 20)
            }
        }
        // Full width, leading: with only the short empty line, Home's centred VStack would otherwise
        // shrink this to fit and move the header to the middle.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .onAppear { refresh(sweep: true) }
        .onReceive(NotificationCenter.default.publisher(for: TodayFeed.didChange).receive(on: DispatchQueue.main)) { _ in refresh(sweep: false) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh(sweep: true) }
        }
    }

    /// Notifications off (or never asked): nothing reaches the phone, so nothing can be saved here.
    private var notificationsOffCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notifications are off")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            Text("Turn on notifications (even Quiet mode) so that Peer Pressure works correctly with Peers.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task {
                    switch NotificationAction(permissions.notifications) {
                    case .askForAlerts: await permissions.requestAlerts()
                    case .openSettings: permissions.openNotificationSettings()
                    case .none: break
                    }
                }
            } label: {
                Text("Turn On")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(primaryColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(primaryColor.opacity(0.1)))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.1)))
        .padding(.horizontal, 20)
    }

    private var visibleItems: [TodayFeed.Item] {
        showAll ? items : Array(items.prefix(collapsedCount))
    }

    private func row(_ item: TodayFeed.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if !item.title.isEmpty {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                }
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Text(item.at, style: .time)
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    TodayFeed.dismiss(id: item.id)
                    items.removeAll { $0.id == item.id }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(primaryColor.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Reloads from the store. With `sweep`, first copies in anything still in Notification Center
    /// that no code path saw (e.g. arrived on a build without the extension flag).
    private func refresh(sweep: Bool) {
        guard sweep else { items = TodayFeed.items(); return }
        Task { await permissions.refresh() }
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            for n in delivered { TodayFeed.record(n.request, at: n.date) }
            DispatchQueue.main.async { items = TodayFeed.items() }
        }
    }
}

#Preview {
    TodayFeedView()
}
