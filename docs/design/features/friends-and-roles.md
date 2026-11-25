# Friends and roles

Users add each other as friends, then add a friend as a **peer**. Coach and trainee were replaced by
peers on 2026-11-22: see [peers.md](peers.md) for the peer behaviour and copy.

## Behaviour

- Friend and role requests go through the `role-requests` Cloud Run service, which sends a push to
  the other person (works with the app closed).
- Ending a relationship or unfriending is silent.
- Declining a request is silent (not decided otherwise).

## Copy

| When | Title | Body |
|---|---|---|
| Friend request received | `Friend Request` | `Sam Trainee sent you a Friend request. 👋` |
| Friend request accepted | `Friend Request` | `Sam Trainee accepted your Friend request! 🎉` |
| Wants to be your Peer | `Peer Request` | `Sam Trainee wants to be your Peer. 🤝` |
| Peer request accepted | `Peer Request` | `Sam Trainee accepted your Peer request! 🎉` |

## Decisions

- 2026-10-11: Friend requests moved to the `role-requests` service with push notifications.
- 2026-11-11: Request notifications use a fixed title (`Friend Request`, `Coach Request`, `Trainee Request`) and name the person (full name) in the body.
- 2026-11-22: Coach and trainee requests became Peer requests (`Peer Request`); see peers.md.

## Where it lives

- `cloudrunfunctions/role-requests.js` (`sendAlertPush` calls); app fallback in
  `PPTAMinimal/PPTAMinimalApp.swift`.

## Open questions

- Should a declined request notify the requester?
