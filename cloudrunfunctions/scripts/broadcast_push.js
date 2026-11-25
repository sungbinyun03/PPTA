'use strict';

// One-off: send a plain push notification to every PPTA user (or a chosen few), e.g.
// "Build 6 is out. Please update in TestFlight." Works on every build: iOS shows the banner
// itself, no app code involved. Tapping it just opens the app.
//
// It reads each user's `fcmToken` from `users/{uid}` (the same token the servers use for peer
// pushes), skips users without one, and sends through Firebase Cloud Messaging. Nothing is
// written to Firestore. Without --send it only prints who it would reach.
//
// Run (Application Default Credentials for the PPTA project):
//   gcloud auth application-default login
//   cd cloudrunfunctions/scripts && npm install
//   node broadcast_push.js --title "Build 6 is out" --body "Update in TestFlight to keep using PPTA."
//       → dry run: lists recipients, sends nothing
//   node broadcast_push.js --title "…" --body "…" --only <yourUid> --send
//       → sends to you only (check how it looks)
//   node broadcast_push.js --title "…" --body "…" --send
//       → sends to everyone

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'ppta-3a347';

function argValue(args, name) {
  const i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

/// Pure: one recipient per distinct token. `users` is [{ uid, name, fcmToken }]; `only` is a set
/// of uids or null for everyone. Exported for tests.
function planRecipients(users, only = null) {
  const seen = new Set();
  const recipients = [];
  for (const u of users) {
    if (only && !only.has(u.uid)) continue;
    const token = typeof u.fcmToken === 'string' ? u.fcmToken.trim() : '';
    if (!token || seen.has(token)) continue;
    seen.add(token);
    recipients.push({ uid: u.uid, name: u.name || '(no name)', token });
  }
  return recipients;
}

/// Pure: the FCM message for one token. Alert push, default sound, kept by APNs for 24 hours if
/// the phone is offline. Exported for tests.
function buildMessage(token, title, body) {
  return {
    token,
    data: { type: 'broadcast' },
    apns: {
      headers: {
        'apns-priority': '10',
        'apns-push-type': 'alert',
        'apns-collapse-id': 'broadcast',
        'apns-expiration': String(Math.floor(Date.now() / 1000) + 24 * 3600),
      },
      payload: { aps: { alert: { title, body }, sound: 'default' } },
    },
  };
}

async function main() {
  const args = process.argv.slice(2);
  const title = argValue(args, '--title');
  const body = argValue(args, '--body');
  const onlyArg = argValue(args, '--only');
  const send = args.includes('--send');

  if (!title || !body) {
    console.error('Usage: node broadcast_push.js --title "…" --body "…" [--only uid1,uid2] [--send]');
    process.exit(1);
  }

  const admin = require('firebase-admin');
  admin.initializeApp({ projectId: PROJECT_ID });
  const db = admin.firestore();

  const snap = await db.collection('users').get();
  const users = snap.docs.map((d) => ({ uid: d.id, name: d.get('name'), fcmToken: d.get('fcmToken') }));
  const only = onlyArg ? new Set(onlyArg.split(',').map((s) => s.trim()).filter(Boolean)) : null;
  const recipients = planRecipients(users, only);

  console.log(`Project: ${PROJECT_ID}`);
  console.log(`Title:   ${title}`);
  console.log(`Body:    ${body}`);
  console.log(`Users:   ${users.length}, reachable: ${recipients.length}${only ? ` (limited to --only)` : ''}`);
  for (const r of recipients) console.log(`  ${r.uid}  ${r.name}`);

  if (!send) {
    console.log('\nDry run: nothing sent. Add --send to send.');
    return;
  }

  let ok = 0;
  const failed = [];
  for (let i = 0; i < recipients.length; i += 500) {
    const batch = recipients.slice(i, i + 500);
    const res = await admin.messaging().sendEach(batch.map((r) => buildMessage(r.token, title, body)));
    res.responses.forEach((resp, j) => {
      if (resp.success) ok += 1;
      else failed.push(`${batch[j].uid} ${batch[j].name}: ${resp.error && resp.error.code}`);
    });
  }
  console.log(`\nSent: ${ok}, failed: ${failed.length}`);
  for (const f of failed) console.log(`  ${f}`);
}

if (require.main === module) {
  main().catch((e) => {
    console.error(e);
    process.exit(1);
  });
}

module.exports = { planRecipients, buildMessage };
