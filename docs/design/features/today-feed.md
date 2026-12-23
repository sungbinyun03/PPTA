# Today feed

A list on Home of every notification this phone showed today, with its note. Stored on the phone.

## Behaviour

- Home order: Peers row, **Today**, Daily Screen Time.
- Each row: the notification's title and body (a note shows in the body, in quotes) and the time.
  Newest first. The first 5 show; `Show all (N)` expands, `Show less` collapses.
- Clears at the device's local midnight.
- Read-only.
- Saved on the phone (App Group, `TodayFeed`), keyed by notification id so nothing doubles up:
  - The notification service extension saves every server push, even with PPTA closed. Every
    server alert push carries `mutable-content` (statusupdate, role-requests, lockapp, unlockapp).
  - The app's own local notifications (NotificationManager, the DeviceActivity monitor) are saved
    when posted.
  - The app saves notifications that arrive while it's open, and ones the user taps.
  - When Home appears or the app comes to the front, anything still in Notification Center is
    copied in.
- Not saved: anything when notifications are off for PPTA; a push that never reached the phone.
- Notifications off (quiet counts as on): a card above the list asks to turn them on. `Turn On`
  shows iOS's prompt if PPTA never asked, otherwise opens PPTA's notification settings. It goes
  away once they're on (checked whenever Home appears or the app comes to the front).

## Copy

| Where | Copy |
|---|---|
| Header | `Today` |
| Empty | `Nothing yet today.` |
| Expand / collapse | `Show all (N)` / `Show less` |
| Notifications off | `Notifications are off` / `Turn on notifications (even in quiet mode) so Today shows what your Peers do.` / `Turn On` |

Rows use the notification's own title and body (see the notification copy tables).

## Decisions

- 2026-12-23: Feed stored on the phone for now, like today's notes; a server log is parked
  (roadmap/tabs-and-feed.md). Placed on Home between Peers and Daily Screen Time until the tabs
  redesign.
- 2026-12-23: Every server alert push wakes the notification service extension (`mutable-content`)
  so the feed is complete while PPTA is closed.

- 2026-12-23: With notifications off, Today asks to turn them on, in the permissions wording
  (turn on, quiet counts as on).

## Where it lives

- `PPTAMinimal/Models/ActionMessage.swift` (`TodayFeed`), `PPTAMinimal/Views/Home/TodayFeedView.swift`,
  `PPTAMinimal/Views/HomeView.swift`.
- Recorders: `PPTANotificationService/NotificationService.swift`, `PPTAMinimalApp.swift` (willPresent,
  didReceive), `Managers/NotificationManager.swift`, `AppMonitor/DeviceActivityMonitorExtension.swift`.
- Server flag: `cloudrunfunctions/statusupdate.js`, `role-requests.js`.

## Open questions

- Should Friends' (not Peers') updates appear here once the tabs redesign lands?
