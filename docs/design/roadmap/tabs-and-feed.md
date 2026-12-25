# Tabs: social Home, Screen Time, Friends

Status: mostly decided (2026-11-21).

## Idea
Three tabs:
1. **Home** (social): your peers and their statuses, plus an activity feed of what happened with
   your peers and stat updates from friends.
2. **Screen Time**: today's breakdown sheet from Home, as its own tab, plus other stats.
3. **Friends**: as today.


## Decided
- 2026-11-21: **Feed has two layers.**
  - Peers: every event that is a push today (hit limit, asked for more time, locked, given extra
    time, Pressure on/off) appears for that person's peers, so a missed or failed push is still
    seen.
  - All friends (peers included): milestones, persona changes and social events (new peers or
    friends), to liven things up.
- 2026-11-21: **Read-only feed** for now. Emoji reactions are the likely next step.
- 2026-11-21: **No leaderboard for now; parked.** Home already holds the peers row and the feed, so
  there may be no room. Revisit alongside Screen Time totals.
- 2026-11-21: **Your own status moves to the Screen Time tab** (ring, time used vs limit, Pressure,
  lock or extra time). Home is only others. Your profile picture in Home's top-left corner gets the
  same status ring as peers, so your state is still visible at a glance.
- 2026-11-21: **Screen Time tab layout:** today's usage on top (ring, breakdown), your raw stats below
  with today / week / year / all time. Settings stays for settings.

## Built so far
- 2026-12-23: A phone-only `Today` list on Home (features/today-feed.md): every notification this
  phone showed today. A stand-in for the feed until the tabs redesign and a server log.

- 2026-12-25: **Screen Time tab** between Home and Friends: today's full breakdown (ring and app
  list) with the Commitment Streak and its info popover. The Daily Screen Time card on Home is gone.
- 2026-12-25: Your profile picture (top left, every tab) carries your own status ring.

## Open questions

## Server activity log (explored 2026-12-20, not built)
- Shape agreed for later: one `activity` entry per event with an `audience` list (actor, target,
  the subject's Peers), not one copy per recipient. One write per event; reads only cost for
  entries returned to you. Today-only query needs an (audience, createdAt) index; TTL on `expireAt`.
- Would cover every feed item (locks, extra time, asks, hit limit, App Limits changed, Friend
  requests) and make notes survive missed pushes and reinstalls.
- Rough cost at 500 users: ~$1/month typical, under ~$10/month heavy.
- Parked: notes live on the phone for now (features/peers.md). The unbuilt code is on the local
  branch `backup/server-log`.
