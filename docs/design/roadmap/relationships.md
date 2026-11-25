# Relationships: peers instead of coach and trainee

Status: built 2026-11-22, rollout pending. Current behaviour: `../features/peers.md`.

## Idea
Drop the one-way coach/trainee roles. Two options on the table:
- **Peers**: a tier above friends, two-way. Peers lock and give extra time to each other, and get
  each other's pushes. Friends only see stat updates in the feed.
- **Friends only**: every friend holds every other friend accountable, no extra tier.

## Today
`coachIds` / `traineeIds` on each user, role requests (`roleRequests`), coach and trainee pushes,
coach sheet, trainee status. See `../features/friends-and-roles.md`.

## Decided
- 2026-11-21: **Peers tier.** Peers are two-way: each can lock the other and give extra time, and
  each gets the other's pushes. Plain friends only see stats in the feed. Why: consent stays explicit,
  pushes stay relevant, and friends become the social layer.

- 2026-11-21: **Request + accept.** One sends "Add as Peer", the other accepts (today's role request,
  one type). Either can remove the peer link anytime.
- 2026-11-21: **Migration: all coach/trainee links become peer links**, both ways, with a one-time note
  in the app. Why: simple, and the beta group is small and friendly.
- 2026-11-21: **Pressure Off means nobody can lock you**, as today. Peers still get the "turned Off"
  push, and you can still lock peers whose Pressure is On.
- 2026-11-21: **Called "peer"** in the app ("Add as Peer", "Your Peers"), matching Peer Pressure.
- 2026-11-21: **Cap of 10 peers.** Keeps the circle tight and pushes manageable. Anyone over 10 after
  migration keeps their links but can't add more until under 10. Inviting enough people raises
  the cap to 20 (see `sharing.md`).
- 2026-11-22: **Stored as a mutual coach + trainee link** (each peer in the other's `coachIds` and
  `traineeIds`), so lock auth, push fan-out, badge and account deletion work unchanged. A one-off
  script makes existing links two-way (dry run and undo log first). A clean `peerIds` rewrite is
  tech debt (worth-revisiting.md).
- 2026-11-22: **Peers home row:** one row; ring = the peer's status, lock badge = that peer locked
  you. Sort: needs attention, locked you, the rest.
- 2026-11-22: **Forced update.** Build 6 adds a minimum-build check (Firestore `config/app`,
  `minimumBuild`) with a blocking "Update required" screen. Builds below 6 are expired in TestFlight
  once build 6 is available to every group.

## Open questions
