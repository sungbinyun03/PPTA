# Design changelog

Newest first. Each entry: what was added, changed, removed or fixed, why, and the commit.










## 2026-12-25: Colour titles capitalised; Home spacing
- **Changed** colour titles read `Green: All clear`, `Red: Over your limit`, `Grey: Locked`,
  `Blue: Extra time` (How It Works and the Screen Time `?`).
- **Changed** Home: more space above the Peers header and between it and the circles, matching the
  Daily Feed's spacing.
- **Fixed** the Peers tip said `(orange ring)`; the over-limit ring is red.
- **Removed** the Not Tracking banner on Home too; the setup card already covers App Limits not
  being set up.

## 2026-12-25: What the Colors Mean; Home status banners removed
- **Added** a second How It Works page, `What the Colors Mean` (green all clear, red over your
  limit, grey locked, blue extra time; no ring = App Limits off). Onboarding gets it as its own step
  after the steps; Settings → How It Works reaches it with `Next`. Copy in features/peers.md.
- **Added** a `?` next to `TODAY'S SCREEN TIME` on the Screen Time tab: what the number is, plus
  the ring colours. Its row was dropped from the Commitment Streak popover.
- **Removed** the status banners on Home (All Clear, Limits Exceeded, Apps Locked, Extra Time).
  The setup banner (Not Tracking) stays.
- **Fixed** the profile ring entry below, which named the wrong colours.
- Why: the ring on your picture now carries your status on every tab, so the banners repeated it;
  the colours needed explaining somewhere people look.

## 2026-12-25: "Screen Time" written as two capitalised words everywhere
- **Changed** every in-app string, notification and design doc now says `Screen Time` (was
  `screen time`): the halfway / 5 min / 2 min warnings, the Home limit banner and Peer tip, the
  time limit sheet, the onboarding intro and invite text, and the Screen Time report's empty state.
- Why: match the tab name and how Apple writes it.

## 2026-12-25: Profile status ring is a thin line
- **Changed** the ring on your profile picture is now a thin line with a small gap around the
  picture, and the picture is back to its original size.
- Why: the thick Peer-style ring made the picture bigger and pushed past the header.

## 2026-12-25: Your status ring on your profile picture
- **Added** the profile picture at the top left (every tab) carries your own status ring, in the
  same colours as the Peer circles: red when over your limit, dark grey when locked, blue during
  extra time, green when all clear; none while App Limits are off.
- Why: see your own state from any tab now that Screen Time has its own tab.

## 2026-12-25: Screen Time tab
- **Added** a `Screen Time` tab (hourglass) between Home and Friends: header `Screen Time` /
  `Your tracked apps today`, the Commitment Streak (with the info popover from Home), then today's
  ring and list of tracked apps.
- **Removed** the Daily Screen Time card from Home (and its `Tap for full breakdown` sheet).
- Why: Home becomes social (Peers, Daily Feed); your own numbers get their own tab
  (roadmap/tabs-and-feed.md).

## 2026-12-25: Daily Feed: renamed, dismissable, one state at a time
- **Changed** `Today` → `Daily Feed`.
- **Added** a small x on each row dismisses it for the rest of the day.
- **Changed** with notifications off, the feed shows only `Notifications are off` /
  `Turn on notifications (even Quiet mode) so that Peer Pressure works correctly with Peers.` /
  `Turn On`, and no rows.

## 2026-12-23: Full names in every notification
- **Changed** the acting Peer in other Peers' status notifications is named in full:
  `Alex Coach gave them 10 minutes. ⏳` / `Alex Coach cut off their apps. 🔒` (statusupdate and the
  app's fallback copy).
- **Changed** the phone's own fallback banner for a lock or 10 more minutes (shown only when a push
  arrives without text) is titled with the Peer's full name, like the server's banner.
- Why: notifications name people in full, first and last.

## 2026-12-23: Today feed on Home
- **Added** a `Today` list on Home (between Peers and Daily Screen Time): every notification the
  phone showed today, with its note, newest first; clears at midnight (features/today-feed.md).
- **Changed** server: every alert push now wakes the notification service extension
  (`mutable-content`), so the feed is saved while PPTA is closed. Wording unchanged.
- **Added** with notifications off, Today shows `Notifications are off` / `Turn on notifications (even
  in quiet mode) so Today shows what your Peers do.` / `Turn On`.
- Why: one place to see the day's Peer activity without a server log yet.

## 2026-12-20: Today's notes on the Peer's profile; no pop-open notes
- **Changed** a Peer's profile lists all their notes to you from today, newest first, with the
  action's emoji (lock, 10 more minutes, ask for time); cleared at midnight. Kept on the phone (App
  Group), recorded by the notification service extension even when PPTA is closed. Badge tooltips
  show the Peer's latest note.
- **Removed** note tooltips opening by themselves on Home (tapping the lock notification still opens
  the lock tooltip).
- Why: notes disappeared once a lock or snooze was replaced, and pop-ups were noisy. A server log
  (for the future feed) was explored and parked (roadmap/tabs-and-feed.md).

## 2026-12-20: One remove button on the profile
- **Changed** a Peer's profile shows only `Remove Peer`; `Remove Friend` appears once they're not a
  Peer. Remove Friend confirm: `This removes Sam as a Friend. You can add them again later.`
- Why: removing a Friend silently ended the Peer link too; now it's one deliberate step at a time.

## 2026-12-20: One-time note title
- **Changed** `Coaches and trainees are now Peers` → `Coaches and Trainees are now combined into Peers`.
- Why: says what happened; Coaches and Trainees capitalised like Peers.

## 2026-11-24: Announcements from config/app
- **Added** an optional `announcement` in Firestore `config/app` (id, title, body, optional link
  button, optional build range), shown once per id as an app alert (features/announcements.md).
- Why: surveys and "please update" messages without a new build.

## 2026-11-24: Peer limit shown on the profile button
- **Changed** when you or they already have 10 Peers, the profile's `Add as Peer` / `Accept Peer`
  button is greyed out: `Sam has the max 10 Peers` / `You have the max 10 Peers` (Decline still works).
- Why: say why before the tap instead of an error after it.

## 2026-11-23: Friend and Peer capitalised; How It Works steps
- **Changed** every user-facing Friend / Peer is capitalised (app, notification service, shield,
  monitor, server pushes and errors), e.g. `Your Peers have been notified`, `sent you a Friend request`.
- **Changed** How It Works step 2: `Add Friends` / `Find them by phone number. Friends get high-level
  updates on how you're doing (Coming Soon).`; step 3: `Pair up` → `Make Friends your Peers` /
  `Peers keep you accountable day to day. Open their profile and tap Add as Peer.`
- **Fixed** local notification fallback title `Your trainee` → `Your Peer`.
- **Added** `cloudrunfunctions/scripts/broadcast_push.js`: one-off push to every user (dry run by default).
- Why: Friend and Peer are app terms; onboarding explains what each one does.

## 2026-11-22: Coaches and trainees become peers; forced update
- **Changed** coach and trainee are replaced by **peers**: two-way, request + accept (`Add as Peer`),
  cap 10, removable anytime except while your own apps are locked. Stored as a mutual coach +
  trainee link so lock auth, push fan-out, badge and account deletion are unchanged (features/peers.md).
- **Changed** Home: the Trainees and Coaches rows become one **Peers** row (ring = their status,
  badge = they locked you). Friend profile: one peer button instead of two role buttons; a peer's
  sheet offers both Lock / Give 10 More Minutes and Ask for 10 Min.
- **Changed** server `role-requests`: every role (peer, or coach / trainee from older builds) makes
  a two-way peer link; removing clears both directions; adding someone who already asked accepts
  theirs; `Peer Request` push copy; cap errors.
- **Changed** copy, coach/trainee → peer: Home banners and tips, App Limits (info, saved alert,
  categories alert), Alerts settings, permissions screen, onboarding (intro, find-a-coach step, How it
  works, profile name), shield hint, lock push hint ("Head to a peer's profile…"), limit-hit
  notification ("your peers have been notified"), fallback names (`Your Peer`, `A Peer`), setup card.
- **Added** `cloudrunfunctions/scripts/migrate_peers.js`: makes every existing link two-way (dry
  run, backup, restore). Run once after the server deploy.
- **Added** forced update: Firestore `config/app.minimumBuild` and an undismissable `Update
  required` screen (`AppVersionGate.swift`); rules allow anyone to read `config`.
- **Added** one-time note for people who had coaches or trainees.
- **Removed** the unused No Coaches / No Trainees Home cards.
- Why: peers are the base for stats, the feed and personas (roadmap/README.md).

## 2026-11-22: Hardcore removed; App Limits are On or Off
- **Removed** Hardcore (auto-lock at the limit). Hitting the limit always tells coaches, who decide.
  Removed with it: the Hardcore pill, the "Hardcore mode locked <app>" shield title, the Hardcore
  Home banner line and trainee notification, the repeat-fire shield re-assert, the Standard ↔
  Hardcore coach notice, and the Standard → Hardcore streak exception. Deleted the unused
  `PressureLevelCard.swift`.
- **Changed** the word "Pressure" is gone from the UI: the setting is **App Limits On / Off** (App
  Limits screen, Home card `App Limits Off`, Settings, friend profile tile, lock-ended lines).
  Internal names stay (`PressureLevel.off` / `.on`; On is still stored as `Standard`).
- **Added** a one-time silent move for Hardcore users: written back as On without a coach notice; a
  Hardcore lock that is up is lifted and usage re-checked.
- **Kept** for trainees on older builds: the `hardcoreLimit` coach copy and the server's
  `levelChanged` copy (see worth-revisiting.md).
- Why: keep the app streamlined; peers decide (roadmap/remove-hardcore.md).

## 2026-11-21: Roadmap for the next big versions
- **Added** `roadmap/`: one file per planned feature (remove Hardcore, peers, stats, tabs and feed,
  personas, ads and in-app purchases, invite link), with the decisions made in chat, open questions
  and the agreed order. Nothing built yet.

## 2026-11-16: Permissions screen, quiet notifications, launch reminder

- **Added**: a permissions screen (Screen Time + notifications, with why), as an onboarding step
  after App Limits and as a reminder over the app on each launch while either is missing ("Not now"
  to skip). Settings → Alerts to choose Alerts or Quiet.
- **Changed**: launch requests quiet (provisional) notifications silently instead of showing iOS's
  prompt with no context, so locks apply while PPTA is closed even for people who never answer.
  Find Coach no longer asks for notifications.
- **Why**: the lock extension only runs when notifications are on, and the app can't require them.
- **Rollout**: next app build. See features/permissions.md.

## 2026-11-15: Coach/trainee request pushes were never delivered

- **Fixed**: "Coach Request" / "Trainee Request" pushes and their "accepted" pushes were rejected by
  Apple since server-composed alerts shipped (`876bc9a`): the push's `apns-collapse-id` was
  `roleReq-<requester>_<target>_<role>`, about 73 bytes, over APNs' 64-byte limit. Long ids are now
  hashed (`role-requests.js` `apnsCollapseId`). Friend request pushes were unaffected.

## 2026-11-15: Red count on the app icon

- **Added**: PPTA's app icon shows how many things are waiting on you: trainees needing attention,
  trainees asking you for more time, and incoming friend and coach/trainee requests. Every push
  carries the current total, so it updates while PPTA is closed. See features/app-badge.md.
- **Why**: Chee Seng: make it clearer when something needs doing.
- **Rollout**: pushes carry the count on deploy; the in-app count and silent-push handling with the
  next build.

## 2026-11-15: Changing App Limits lifts locks and starts over

- **Changed**: App Limits is never disabled, even for a cut-off Hardcore trainee. Any save lifts
  every lock (Hardcore's or a coach's) and cancels extra time, then re-checks today's usage under
  the new limits: still over means attention needed again (Standard) or locked again (Hardcore).
  Coaches get the "after going over their limit" notification; the coach sheet says
  `Sam changed their App Limits, so their lock ended.`
- **Fixed**: the coach sheet's stalled extra-time row said "snooze".
- **Fixed**: the "lock ended" row (Pressure Off / App Limits) showed only to a coach who had sent
  that lock from the sheet in the same session; it now shows to every coach for the rest of the day.
- **Removed**: the lock screen's "Ask a coach for more time" button (and the notification it posted).
- **Why**: the notification is the deterrent, not a disabled screen; the limits should always
  reflect what the trainee chose.

## 2026-11-15: "Snooze" leaves the UI

- **Changed**: every user-facing "snooze" now says what happens: coaches **Give 10 More Minutes**, trainees
  **Ask for 10 Min**, the state is **Extra time**. Notifications: `Alex gave them 10 minutes. ⏳`,
  `Their 10 minutes ran out, so they're locked again. 🔒`, `Gave you 10 minutes ⏳ Make them count!`,
  `Extra Time's Up! 🔒`, and "ask for a snooze" hints read "ask for 10 more minutes". Full list in
  locks-and-snoozes.md, coach-notifications.md and trainee-notifications.md.
- **Unchanged**: code and Firestore names (`snoozedLock`, `snoozeRequestedCoachIds`, `unlockapp`).
- **Why**: "snooze" confused users; "10 minutes" says exactly what they get.
- **Rollout**: push copy on deploy; in-app copy with the next TestFlight build.

## 2026-11-11: Pressure Off is an emergency exit; coaches hear about it

- **Changed**: turning Pressure Off lifts a coach lock too (it used to stay, with an in-app `Coach
  lock stays on`). The ended lock doesn't come back if Pressure goes back on the same day. Cut-off
  Hardcore trainees can now switch to Off (only to Off). The coach sheet says
  `Sam turned Pressure off, so their lock ended.`
- **Added**: any App Limits save after going over the limit (attentionNeeded, cutOff, snoozed) tells
  coaches `Changed their App Limits after going over their limit! They're cheating 👹`.
- **Removed**: the `Coach lock stays on` message.
- **Why**: let people reach their apps in an emergency; coaches are told instead.
- **Rollout**: server copy on deploy; the app behaviour with the next TestFlight build.

## 2026-11-11: Notifications titled with the person's name

- **Changed**: coach notifications about a trainee (limit, locks, snoozes, more-time asks, reinstall,
  App Limits) and the trainee's lock/snooze notifications are titled with the other person's full
  name; the body says what happened. Friend, coach and trainee requests are titled `Friend Request`,
  `Coach Request`, `Trainee Request`, with the person's full name in the body. More-time asks gain 🛐.
  The trainee's own screen time warnings are unchanged.
- **Why**: matches how other apps word notifications about a person.
- **Rollout**: server copy changes on deploy; the app's fallback copy with the next TestFlight build.

## 2026-11-11: App Limits notifications say what changed

- **Changed**: coaches now get a specific notification for Pressure off, Pressure on, a Standard ↔
  Hardcore switch, monitored apps changed, time limit changed (from → to), or both. Anything that may
  involve the app selection asks the coach to get a screenshot. Turning Pressure off is reported alone.
  Edits while Pressure stays off are no longer reported.
- **Why**: "changed their App Limits" didn't tell coaches what to look at.
- **Rollout**: server first (older app builds still get the generic copy); the detail appears once
  testers have the new app build.
- Also added these design docs. Folded in the live parts of the old
  `NOTIFICATIONS_AUDIT.md` (trainee and friend notification copy, checked against the code); the rest
  is archived in `archive/notifications-audit-2026-08.md`.

## 2026-11-11: Limit notification puts the limit in the body

- **Changed**: title back to `Sam hit their time limit! 👀`; body starts `Their limit is 1 hr 4 min.`
  Hardcore auto-lock uses the same title. Commit `937958b`.
- **Why**: `1h 15m` in the title read awkwardly.

## 2026-11-11: Deploy pipeline fixes

- **Fixed**: key check uses `grep` (`67169f2`); deploys run in three batches (`776a835`, `b6d5369`).
- **Why**: Google's image dropped `python3`; five parallel deploys hit a Cloud Build quota.

## 2026-11-10: Limit named in the coach's limit notification

- **Changed**: the limit appeared in the title (`Sam hit their 1h 15m limit! 👀`). Commit `dbc7c66`.
  Superseded on 2026-11-11.

## 2026-10-27: Coach can resend a stalled lock

- **Added**: the delivery row survives reopening the sheet; `Resend` on stalled locks only, for the
  coach who sent it, 60 s cooldown. Commit `20ecc3f`.
- **Why**: after reopening, the Lock button vanished with no explanation, and a lost push left the
  coach stuck.

## 2026-10-27: Backend deploys from `main`

- **Added**: Cloud Build trigger `ppta-functions`. Commits `c081909`, `10e5bae`.

## 2026-10-12: Locks apply while PPTA is closed

- **Added**: notification service extension applies coach lock and snooze pushes. Commit `540db63`.

## 2026-10-11: Snoozes end at midnight

- **Fixed**: a snooze granted near midnight no longer re-locks the trainee on the new day.
  Commit `325dae3`.
