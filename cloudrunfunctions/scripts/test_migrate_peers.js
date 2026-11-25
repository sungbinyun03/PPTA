'use strict';
// Run: node --test cloudrunfunctions/scripts/test_migrate_peers.js (stubs firebase-admin).
const test = require('node:test');
const assert = require('node:assert');
const Module = require('node:module');

const origLoad = Module._load;
Module._load = function (request, ...rest) {
  if (request === 'firebase-admin') return { initializeApp() {}, firestore: () => ({}) };
  return origLoad.call(this, request, ...rest);
};
const { planPeerLinks } = require('./migrate_peers.js');
Module._load = origLoad;

test('a one-way coach link becomes two-way on both users', () => {
  const plan = planPeerLinks({
    alex: { coachIds: [], traineeIds: ['sam'] },
    sam: { coachIds: ['alex'], traineeIds: [] },
  });
  assert.deepEqual(plan, {
    alex: { addCoachIds: ['sam'], addTraineeIds: [] },
    sam: { addCoachIds: [], addTraineeIds: ['alex'] },
  });
});

test('a half-written link (one side only) is healed', () => {
  const plan = planPeerLinks({ alex: { traineeIds: ['sam'] }, sam: {} });
  assert.deepEqual(plan.sam, { addCoachIds: ['alex'], addTraineeIds: ['alex'] });
});

test('already mutual: nothing to do; deleted accounts and self are skipped', () => {
  assert.deepEqual(planPeerLinks({
    alex: { coachIds: ['sam', 'ghost', 'alex'], traineeIds: ['sam'] },
    sam: { coachIds: ['alex'], traineeIds: ['alex'] },
  }), {});
});
