# Announcements and forced update

Messages and update requirements set by hand in Firestore, with no new build. Build 6 and later.

## Behaviour

- The app reads Firestore `config/app` at launch and whenever it comes to the front.
- **Forced update:** if this build is lower than `minimumBuild`, a full-screen `Update required`
  page covers everything and can't be dismissed. Its Update button opens TestFlight.
- **Announcement:** the optional `announcement` map is shown as an app alert, once per `id` per
  phone. With `button` and an http(s) `url` there's a second button that opens the link; otherwise
  it's text and OK. Tapping either button, or outside the alert, marks it seen.
- `minBuild` / `maxBuild` limit which builds see it (either can be left out).
- Never shown over the Update required page or the launch screen.
- Missing doc, missing fields, a bad link, offline or a read error: nothing is shown and the app
  opens normally.
- To show a new announcement, change `id`. Reusing an old `id` shows nothing to phones that saw it.

### config/app fields

| Field | Type | Example |
|---|---|---|
| `minimumBuild` | number | `6` |
| `announcement.id` | string | `survey-dec` |
| `announcement.title` | string | `Got 2 minutes?` |
| `announcement.body` | string | `Tell us how Peers are going.` |
| `announcement.button` | string, optional | `Take the survey` |
| `announcement.url` | string, optional | `https://forms.gle/…` |
| `announcement.minBuild` / `maxBuild` | number, optional | `maxBuild: 6` |

## Copy

| Where | Copy |
|---|---|
| Update page | `Update required` / `This version of PPTA is no longer supported. Update to keep using it.` / `Update` |
| Announcement buttons | `OK` (always) + the doc's `button` text (with a link) |

Announcement title and body come from the doc.

## Decisions

- 2026-11-22: Forced update via `config/app.minimumBuild`; fails open so a bad read never locks
  anyone out. Builds below 6 are expired in TestFlight instead (they don't have the check).
- 2026-11-24: Announcements live in the same doc (no new SDK, edited in the Firestore console),
  shown once per `id`, optional link button. Chosen over Firebase In-App Messaging.
- For builds 5 and older, use `cloudrunfunctions/scripts/broadcast_push.js` (a plain push).

## Where it lives

- `PPTAMinimal/Managers/AppVersionGate.swift`: reads `config/app`, `isUpdateRequired`,
  `parseAnnouncement`, `shouldShow`, `UpdateRequiredView`, `AnnouncementOverlay`.
- `PPTAMinimal/PPTAMinimalApp.swift`: the overlays and the launch / foreground checks.
- `firebase/firestore.rules`: `config` is readable by anyone, writable only in the console.
- Seen ids: `UserDefaults` key `announcementSeenIds`.

## Open questions

- None.
