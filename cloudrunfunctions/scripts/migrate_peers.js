'use strict';

// One-off: coaches and trainees become peers (2026-11-22). A peer link is stored as a mutual
// coach + trainee link: each person is in the other's coachIds AND traineeIds. This makes every
// existing link two-way. It only ADDS entries; nothing is removed or renamed.
//
// Links are collected from both sides of every pair, so a half-written link (one side only) is
// healed too. Only links between users who both still have a userSettings doc are written.
//
// Run (Application Default Credentials for the PPTA project):
//   gcloud auth application-default login
//   cd cloudrunfunctions/scripts && npm install
//   node migrate_peers.js --dry-run     # prints every change, writes nothing
//   node migrate_peers.js               # writes, and saves the before-state to a backup file
// Undo: node migrate_peers.js --restore peers-backup-<timestamp>.json

const fs = require('node:fs');
const admin = require('firebase-admin');

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'ppta-3a347';
admin.initializeApp({ projectId: PROJECT_ID });
const db = admin.firestore();

const args = process.argv.slice(2);
const dryRun = args.includes('--dry-run');
const restoreIdx = args.indexOf('--restore');

/// Pure: given { uid: { coachIds, traineeIds } }, the arrays each user should end with, and only
/// for users whose arrays change. Exported for tests.
function planPeerLinks(users) {
  const peers = new Map(Object.keys(users).map((uid) => [uid, new Set()]));
  for (const [uid, s] of Object.entries(users)) {
    for (const other of [...(s.coachIds || []), ...(s.traineeIds || [])]) {
      if (other === uid || !peers.has(other)) continue; // self or deleted account
      peers.get(uid).add(other);
      peers.get(other).add(uid);
    }
  }
  const changes = {};
  for (const [uid, set] of peers) {
    const before = users[uid];
    const coach = new Set(before.coachIds || []);
    const trainee = new Set(before.traineeIds || []);
    const missingCoach = [...set].filter((p) => !coach.has(p));
    const missingTrainee = [...set].filter((p) => !trainee.has(p));
    if (missingCoach.length || missingTrainee.length) {
      changes[uid] = { addCoachIds: missingCoach, addTraineeIds: missingTrainee };
    }
  }
  return changes;
}

async function main() {
  if (restoreIdx !== -1) return restore(args[restoreIdx + 1]);

  const snap = await db.collection('userSettings').get();
  const users = {};
  for (const doc of snap.docs) {
    users[doc.id] = { coachIds: doc.get('coachIds') || [], traineeIds: doc.get('traineeIds') || [] };
  }
  const changes = planPeerLinks(users);
  const uids = Object.keys(changes);

  console.log(`${snap.size} users, ${uids.length} to update${dryRun ? ' (dry run, nothing written)' : ''}.`);
  for (const uid of uids) {
    const c = changes[uid];
    console.log(`${uid}: +coachIds [${c.addCoachIds.join(', ')}] +traineeIds [${c.addTraineeIds.join(', ')}]`);
  }
  if (dryRun || uids.length === 0) return;

  const backupFile = `peers-backup-${Date.now()}.json`;
  fs.writeFileSync(backupFile, JSON.stringify(
    Object.fromEntries(uids.map((uid) => [uid, users[uid]])), null, 2));
  console.log(`Before-state saved to ${backupFile}.`);

  const fv = admin.firestore.FieldValue;
  for (let i = 0; i < uids.length; i += 400) {
    const batch = db.batch();
    for (const uid of uids.slice(i, i + 400)) {
      const c = changes[uid];
      const data = {};
      if (c.addCoachIds.length) data.coachIds = fv.arrayUnion(...c.addCoachIds);
      if (c.addTraineeIds.length) data.traineeIds = fv.arrayUnion(...c.addTraineeIds);
      batch.set(db.collection('userSettings').doc(uid), data, { merge: true });
    }
    await batch.commit();
  }
  console.log('Done.');
}

/// Puts coachIds / traineeIds back exactly as the backup recorded them.
async function restore(file) {
  if (!file) throw new Error('Usage: node migrate_peers.js --restore <backup file>');
  const before = JSON.parse(fs.readFileSync(file, 'utf8'));
  const batch = db.batch();
  for (const [uid, s] of Object.entries(before)) {
    batch.set(db.collection('userSettings').doc(uid),
      { coachIds: s.coachIds, traineeIds: s.traineeIds }, { merge: true });
  }
  await batch.commit();
  console.log(`Restored ${Object.keys(before).length} users from ${file}.`);
}

module.exports = { planPeerLinks };
if (require.main === module) main().catch((e) => { console.error(e); process.exit(1); });
