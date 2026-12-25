# Peers

Coaches and trainees became **peers** on 2026-11-22. A peer is a friend you hold accountable both
ways: each of you can lock the other and give the other extra time, and each gets the other's
pushes. Plain friends see neither (later they'll see stat updates in the feed; roadmap/tabs-and-feed.md).

## Behaviour

- Becoming peers: one taps **Add as Peer** on a friend's profile, the other accepts. Adding someone
  who already asked you accepts their request.
- Either can remove the peer link at any time (**Remove Peer**), except while their own apps are
  locked. Removing a friend also ends the peer link.
- Cap: 10 peers. Neither side can request or accept past 10. Anyone already over 10 keeps their peers
  but can't add more. (Raising it to 20 by inviting people: roadmap/sharing.md.)
- App Limits Off means nobody can lock you; your peers get the "Stopped tracking" push.
- Home: one **Peers** row. The ring is the peer's own status (orange = hit their limit; open their
  profile to lock them). The lock badge / halo is what that peer did to you (locked you, gave you
  extra time). Order: needs attention (hit their limit, or locked and asking you for more time), the
  peer who locked you, then cut off, extra time, all clear, not set up.
- A peer's profile shows both sets of actions: Lock / Give 10 More Minutes when they need it, and
  Ask for 10 Min when you're locked.
- Existing coach/trainee links became two-way peer links (migration script, below). People who had
  any see a one-time note.
- Builds before peers (build 5 and older) still work against the same data: they see each peer as
  both a coach and a trainee, and any request they send is accepted as a peer link.
- Notes: every note a Peer sends you today (with a lock, 10 more minutes, or an ask for time) is on
  their profile, newest first, and clears at midnight. The badge tooltips on Home show their most
  recent note. Tooltips never pop open by themselves; tap a badge to see one. The note is still in
  the notification. Notes are kept on this phone (App Group), recorded by the notification service
  extension while PPTA is closed and by the app while open; one can be missed if its push never
  arrives and the lock is replaced before the app opens. A server log is parked
  (roadmap/tabs-and-feed.md).

## Copy

| Where | Text |
|---|---|
| Profile button | `Add as Peer` / `Requested` / `Accept Peer` + `Decline` / `Remove Peer` |
| Profile button, 10-Peer limit (greyed out; Decline still works) | `Sam has the max 10 Peers` / `You have the max 10 Peers` |
| Profile role line | `Peer` / `Friend` |
| Request push / local fallback | `Peer Request` / `Sam Trainee wants to be your Peer. 🤝` |
| Accepted push / local fallback | `Peer Request` / `Sam Trainee accepted your Peer request! 🎉` |
| Friends tab, incoming request | `Wants to be your Peer` |
| Friends tab, outgoing request | `Peer request` |
| Friends tab, empty | `Add a Friend to get started. Friends can become your Peers.` |
| Home row title | `Peers` |
| Home tip, no peers | `Add a Friend, then open their profile and tap Add as Peer. Peers hold each other accountable.` |
| Home tip, a peer hit their limit | `A Peer hit their Screen Time limit (red ring). Open their profile and lock them!` |
| Home tip, you're locked (no badge) | `Open a Peer's profile and tap Ask for 10 Min.` |
| Avatar tip, peer not set up | `This Peer hasn't fully set their App Limits yet — remind them to get set up so they can start locking in!` |
| Setup card item | `Peers` |
| Remove friend confirm | `This removes Sam as a Friend. You can add them again later.` |
| Cap errors | `You already have 10 Peers.` / `Sam already has 10 Peers.` |
| Can't remove while locked | `You can't remove a Peer while your apps are locked.` |
| One-time note | `Coaches and Trainees are now combined into Peers` / `Peers can lock each other and give each other extra time.` / `Got it` |
| Update required (forced update) | `Update required` / `This version of PPTA is no longer supported. Update to keep using it.` / `Update` |

Other copy changed from coach/trainee to peer: see the CHANGELOG entry (2026-11-22).

### Onboarding: How Peer Pressure Works (steps 2 and 3)

| Step | Title | Detail |
|---|---|---|
| 2 | `Add Friends` | `Find them by phone number. Friends get high-level updates on how you're doing (Coming Soon).` |
| 3 | `Make Friends your Peers` | `Peers keep you accountable day to day. Open their profile and tap Add as Peer.` |

### How It Works, second page: What the Colors Mean

Shown after the steps: in onboarding as its own step (`Next` on the steps page), and from Settings →
How It Works via `Next` (Back returns to the steps). The Screen Time tab's `?` next to
`TODAY'S SCREEN TIME` repeats the colour rows.

Title `What the Colors Mean`. Message `The ring around your picture, and around each Peer's, shows where you stand today.`

| Ring | Title | Detail |
|---|---|---|
| green | `Green: All clear` | `Within your daily time limit.` |
| red | `Red: Over your limit` | `Your Peers are notified and can lock your apps.` |
| dark grey | `Grey: Locked` | `Your apps are locked. Ask a Peer for 10 more minutes.` |
| blue | `Blue: Extra time` | `A Peer gave you 10 minutes. Your apps lock again when it runs out.` |

Footer: `No ring means App Limits are off, so there's nothing to show.`

Screen Time tab popover: `Today's Screen Time` / `The total time spent today across all your tracked apps.`, then `Ring colors` and the four rows above.

## Decisions

- 2026-11-21: Peers tier (two-way), request + accept, called "peer", cap 10, all coach/trainee links
  become peers, App Limits Off means nobody can lock you. See roadmap/relationships.md.
- 2026-11-22: **Stored as a mutual coach + trainee link** (each in the other's `coachIds` and
  `traineeIds`). Lock auth, push fan-out, badge counts and account deletion work unchanged, and
  older builds keep working. Internal names stay coach/trainee (README Terminology). A clean
  `peerIds` rewrite is tech debt (worth-revisiting.md).
- 2026-11-22: One Peers row on Home (ring = their status, badge = they locked you).
- 2026-11-22: Forced update: Firestore `config/app.minimumBuild`; older builds see "Update required".
  Builds before 6 don't have the check and are expired in TestFlight once build 6 is available to
  every group.
- 2026-12-25: Home shows no status banners (Not Tracking, All Clear, Limits Exceeded, Apps Locked,
  Extra Time); the setup card covers App Limits not being set up. The profile ring shows status, explained on How It
  Works → What the Colors Mean.
- 2026-11-23: **Friend and Peer are capitalised** in all user-facing copy (app, extensions, server
  pushes and errors), taglines included, because they're app terms. "Peer Pressure" is the brand.
- 2026-11-23: How It Works step 2 mentions Friends' high-level updates with `(Coming Soon)` until the
  feed ships; step 3 is `Make Friends your Peers`.
- 2026-11-24: At the 10-Peer limit (either side) the profile's Add as Peer / Accept Peer button is
  greyed out and says why, instead of failing on tap. The server still enforces the limit.
- 2026-12-20: The profile shows one remove button at a time: `Remove Peer` for a Peer, `Remove Friend`
  otherwise. A Peer must be removed as a Peer before they can be removed as a Friend.
- 2026-12-20: Notes no longer pop open on Home avatars. A Peer's notes from today live on their
  profile (cleared at midnight); tooltips show their latest note. Stored on the phone for now; a
  server log was explored and parked.

## Where it lives

- Today's notes: `ReceivedNotes` in `PPTAMinimal/Models/ActionMessage.swift`; recorded in
  `PPTANotificationService/NotificationService.swift`, the push handlers in `PPTAMinimalApp.swift`
  and the listeners in `StatusCenterViewModel` (`todaysNotes`, `latestNote`).

- Server: `cloudrunfunctions/role-requests.js` (`acceptAsPeers`, `peerLinkWrites`, `PEER_LIMIT`,
  `pendingRequestBetween`); tests in `test_role_requests_friends.js`.
- Migration: `cloudrunfunctions/scripts/migrate_peers.js` (`--dry-run`, backup, `--restore`).
- App: `StatusCenterViewModel` (`peers`), `TraineeCoachView` (Peers row, `PeerOrder`),
  `FriendProfileViewModel` (`peerAction`, `performPeerPrimary/Secondary`), `FriendsView`,
  `TabNavigator` (one-time note), `AppVersionGate.swift` (forced update), `firebase/firestore.rules`
  (`config`).

## Open questions

- None.
