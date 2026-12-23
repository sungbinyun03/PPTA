'use strict';

// Run: node --test cloudrunfunctions/test_role_requests_friends.js
// Covers the friend-request and peer actions in role-requests.js against an in-memory Firestore. No
// node_modules in this repo, so the SDKs are stubbed at require time; nothing touches Firebase.

const test = require('node:test');
const assert = require('node:assert');
const Module = require('node:module');

let store; // { [collection]: Map<id, data> }
let sent;  // FCM messages
let nextId;

function coll(name) {
  if (!store[name]) store[name] = new Map();
  return store[name];
}

function snapOf(name, id) {
  const data = coll(name).get(id);
  return {
    id,
    exists: data !== undefined,
    ref: docRef(name, id),
    get: (f) => (data ? data[f] : undefined),
    data: () => data,
  };
}

function docRef(name, id) {
  return {
    _kind: 'doc',
    id,
    _name: name,
    get: async () => snapOf(name, id),
    set: async (data, opts) => coll(name).set(id, applyWrite(opts && opts.merge ? coll(name).get(id) : undefined, data)),
    update: async (data) => coll(name).set(id, { ...coll(name).get(id), ...data }),
    delete: async () => coll(name).delete(id),
  };
}

// arrayUnion / arrayRemove sentinels, applied on (merge) set, like Firestore.
function applyWrite(existing, data) {
  const out = { ...(existing || {}) };
  for (const [k, v] of Object.entries(data)) {
    if (v && v.__op === 'union') out[k] = [...new Set([...(out[k] || []), v.v])];
    else if (v && v.__op === 'remove') out[k] = (out[k] || []).filter((x) => x !== v.v);
    else out[k] = v;
  }
  return out;
}

function query(name, filters) {
  return {
    _kind: 'query',
    where: (f, _op, v) => query(name, [...filters, [f, v]]),
    limit: () => query(name, filters),
    get: async () => runQuery(name, filters),
  };
}

function runQuery(name, filters) {
  const docs = [...coll(name).entries()]
    .filter(([, d]) => filters.every(([f, v]) => d[f] === v))
    .map(([id]) => snapOf(name, id));
  return { docs, empty: docs.length === 0, size: docs.length };
}

const fakeDb = {
  collection: (name) => ({
    doc: (id) => docRef(name, id ?? `auto${nextId++}`),
    where: (f, op, v) => query(name, [[f, v]]),
  }),
  runTransaction: async (fn) => {
    const writes = [];
    const tx = {
      get: async (refOrQuery) => refOrQuery.get(),
      set: (ref, data, opts) => writes.push(() => ref.set(data, opts)),
      update: (ref, data) => writes.push(() => ref.update(data)),
      delete: (ref) => writes.push(() => ref.delete()),
    };
    const out = await fn(tx);
    for (const w of writes) await w();
    return out;
  },
  batch: () => {
    const writes = [];
    return {
      set: (ref, data, opts) => writes.push(() => ref.set(data, opts)),
      delete: (ref) => writes.push(() => ref.delete()),
      commit: async () => { for (const w of writes) await w(); },
    };
  },
};

const fakeAdmin = {
  apps: [1],
  initializeApp() {},
  firestore: Object.assign(() => fakeDb, {
    FieldValue: {
      serverTimestamp: () => 'ts',
      arrayUnion: (v) => ({ __op: 'union', v }),
      arrayRemove: (v) => ({ __op: 'remove', v }),
    },
  }),
  auth: () => ({ verifyIdToken: async (t) => ({ uid: t }) }), // token == uid in tests
  messaging: () => ({ send: async (m) => sent.push(m) }),
};

let handler;
const origLoad = Module._load;
Module._load = function (request, ...rest) {
  if (request === '@google-cloud/functions-framework') return { http: (_n, fn) => (handler = fn) };
  if (request === 'firebase-admin') return fakeAdmin;
  return origLoad.call(this, request, ...rest);
};
require('./role-requests.js');
Module._load = origLoad;

async function call(asUid, body) {
  const res = {
    statusCode: 0,
    body: null,
    status(c) { this.statusCode = c; return this; },
    set() { return this; },
    send(b) { this.body = b ? JSON.parse(b) : b; return this; },
  };
  await handler({ method: 'POST', body, get: () => `Bearer ${asUid}` }, res);
  return res;
}

function reset() {
  store = {};
  sent = [];
  nextId = 1;
  coll('users').set('alice', { name: 'Alice Smith', fcmToken: 'tok-alice' });
  coll('users').set('bob', { name: 'Bob Jones', fcmToken: 'tok-bob' });
}

const friendships = () => [...coll('friendships').values()];

test('send creates a pending doc with an id field and pushes the requestee', async () => {
  reset();
  const res = await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.status, 'pending');
  const [doc] = friendships();
  assert.deepEqual(
    { id: doc.id, requesterId: doc.requesterId, requesteeId: doc.requesteeId, status: doc.status },
    { id: res.body.id, requesterId: 'alice', requesteeId: 'bob', status: 'pending' }
  );
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, 'tok-bob');
  assert.equal(sent[0].data.type, 'friendRequestReceived');
  assert.equal(sent[0].apns.payload.aps.alert.title, 'Friend Request');
  assert.equal(sent[0].apns.payload.aps.alert.body, 'Alice Smith sent you a Friend request. 👋');
  assert.equal(sent[0].apns.payload.aps['mutable-content'], 1);
});

test('sending twice is idempotent: one doc, one push', async () => {
  reset();
  await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  const again = await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  assert.equal(again.statusCode, 200);
  assert.equal(friendships().length, 1);
  assert.equal(sent.length, 1);
});

test('sending back to someone who already asked accepts their request', async () => {
  reset();
  await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  const res = await call('bob', { action: 'sendFriendRequest', targetId: 'alice' });
  assert.equal(res.body.status, 'accepted');
  assert.equal(friendships().length, 1);
  assert.equal(friendships()[0].status, 'accepted');
  assert.equal(sent.at(-1).token, 'tok-alice');
  assert.equal(sent.at(-1).data.type, 'friendRequestAccepted');
});

test('send rejects self, unknown users and existing friends', async () => {
  reset();
  assert.equal((await call('alice', { action: 'sendFriendRequest', targetId: 'alice' })).statusCode, 400);
  assert.equal((await call('alice', { action: 'sendFriendRequest', targetId: 'ghost' })).statusCode, 404);
  coll('friendships').set('f1', { requesterId: 'bob', requesteeId: 'alice', status: 'accepted' });
  assert.equal((await call('alice', { action: 'sendFriendRequest', targetId: 'bob' })).statusCode, 409);
});

test('only the requestee can accept; accept pushes the requester once', async () => {
  reset();
  const { body } = await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  assert.equal((await call('alice', { action: 'acceptFriendRequest', id: body.id })).statusCode, 403);
  assert.equal((await call('bob', { action: 'acceptFriendRequest', id: body.id })).statusCode, 200);
  assert.equal(friendships()[0].status, 'accepted');
  assert.equal(sent.at(-1).data.type, 'friendRequestAccepted');
  const pushes = sent.length;
  assert.equal((await call('bob', { action: 'acceptFriendRequest', id: body.id })).statusCode, 200);
  assert.equal(sent.length, pushes, 'double accept sends no second push');
});

test('decline is requestee-only, cancel is requester-only; both delete and tolerate repeats', async () => {
  reset();
  let { body } = await call('alice', { action: 'sendFriendRequest', targetId: 'bob' });
  assert.equal((await call('alice', { action: 'declineFriendRequest', id: body.id })).statusCode, 403);
  assert.equal((await call('bob', { action: 'declineFriendRequest', id: body.id })).statusCode, 200);
  assert.equal(friendships().length, 0);
  assert.equal((await call('bob', { action: 'declineFriendRequest', id: body.id })).statusCode, 200);

  ({ body } = await call('alice', { action: 'sendFriendRequest', targetId: 'bob' }));
  assert.equal((await call('bob', { action: 'cancelFriendRequest', id: body.id })).statusCode, 403);
  assert.equal((await call('alice', { action: 'cancelFriendRequest', id: body.id })).statusCode, 200);
  assert.equal(friendships().length, 0);
});

test('role request pushes keep apns-collapse-id within APNs 64-byte limit for real 28-char uids', async () => {
  reset();
  const a = 'A'.repeat(28);
  const b = 'B'.repeat(28);
  coll('users').set(a, { name: 'Ann Lee', fcmToken: 'tok-a' });
  coll('users').set(b, { name: 'Ben Ong', fcmToken: 'tok-b' });
  coll('friendships').set('f1', { id: 'f1', requesterId: a, requesteeId: b, status: 'accepted' });

  const res = await call(a, { action: 'createRoleRequest', targetId: b, role: 'trainee' });
  assert.equal(res.statusCode, 200);
  const push = sent.find((m) => m.data && m.data.type === 'roleRequestReceived');
  assert.ok(push, 'role request push was sent');
  assert.ok(Buffer.byteLength(push.apns.headers['apns-collapse-id']) <= 64);
});

// ---- Peers (2026-11-22): a peer link is a mutual coach + trainee link ----------------------------

function befriend(a, b) {
  coll('friendships').set(`f-${a}-${b}`, { requesterId: a, requesteeId: b, status: 'accepted' });
}
const settings = (uid) => coll('userSettings').get(uid) || {};
const sorted = (xs) => [...(xs || [])].sort();

test('peer request + accept links both people both ways, with peer copy', async () => {
  reset();
  befriend('alice', 'bob');
  const { statusCode, body } = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'peer' });
  assert.equal(statusCode, 200);
  const req = sent.at(-1).apns.payload.aps.alert;
  assert.deepEqual(req, { title: 'Peer Request', body: 'Alice Smith wants to be your Peer. 🤝' });

  assert.equal((await call('bob', { action: 'acceptRoleRequest', id: body.id })).statusCode, 200);
  assert.deepEqual(sorted(settings('alice').coachIds), ['bob']);
  assert.deepEqual(sorted(settings('alice').traineeIds), ['bob']);
  assert.deepEqual(sorted(settings('bob').coachIds), ['alice']);
  assert.deepEqual(sorted(settings('bob').traineeIds), ['alice']);
  assert.deepEqual(sent.at(-1).apns.payload.aps.alert,
    { title: 'Peer Request', body: 'Bob Jones accepted your Peer request! 🎉' });
});

test('an older build\'s coach request is accepted as a peer link', async () => {
  reset();
  befriend('alice', 'bob');
  const { body } = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'coach' });
  await call('bob', { action: 'acceptRoleRequest', id: body.id });
  assert.deepEqual(sorted(settings('bob').coachIds), ['alice']);
  assert.deepEqual(sorted(settings('bob').traineeIds), ['alice']);
});

test('adding someone who already asked you accepts their request', async () => {
  reset();
  befriend('alice', 'bob');
  await call('bob', { action: 'createRoleRequest', targetId: 'alice', role: 'trainee' });
  const res = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'peer' });
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.accepted, true);
  assert.deepEqual(sorted(settings('alice').coachIds), ['bob']);
  assert.deepEqual(sorted(settings('alice').traineeIds), ['bob']);
});

test('removing a peer removes all four entries, whatever role an old build sends', async () => {
  reset();
  befriend('alice', 'bob');
  coll('userSettings').set('alice', { coachIds: ['bob', 'carol'], traineeIds: ['bob'] });
  coll('userSettings').set('bob', { coachIds: ['alice'], traineeIds: ['alice'] });
  assert.equal((await call('alice', { action: 'removeRoleRelationship', otherId: 'bob', role: 'trainee' })).statusCode, 200);
  assert.deepEqual(settings('alice').coachIds, ['carol']);
  assert.deepEqual(settings('alice').traineeIds, []);
  assert.deepEqual(settings('bob').coachIds, []);
  assert.deepEqual(settings('bob').traineeIds, []);
});

test('can\'t remove a peer while your apps are locked', async () => {
  reset();
  befriend('alice', 'bob');
  coll('userSettings').set('alice', { coachIds: ['bob'], traineeIds: ['bob'], traineeStatus: 'cutOff', isTracking: true });
  const res = await call('alice', { action: 'removeRoleRelationship', otherId: 'bob' });
  assert.equal(res.statusCode, 412);
  assert.equal(res.body.error, "You can't remove a Peer while your apps are locked.");
});

test('cap of 10 peers on either side', async () => {
  reset();
  befriend('alice', 'bob');
  const ten = Array.from({ length: 10 }, (_, i) => `p${i}`);
  coll('userSettings').set('alice', { coachIds: ten, traineeIds: [] });
  let res = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'peer' });
  assert.equal(res.statusCode, 412);
  assert.equal(res.body.error, 'You already have 10 Peers.');

  coll('userSettings').set('alice', {});
  coll('userSettings').set('bob', { coachIds: [], traineeIds: ten });
  res = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'peer' });
  assert.equal(res.statusCode, 412);
  assert.equal(res.body.error, 'Bob already has 10 Peers.');
});

test('accepting refuses when the acceptor reached 10 peers meanwhile', async () => {
  reset();
  befriend('alice', 'bob');
  const { body } = await call('alice', { action: 'createRoleRequest', targetId: 'bob', role: 'peer' });
  coll('userSettings').set('bob', { coachIds: Array.from({ length: 10 }, (_, i) => `p${i}`) });
  const res = await call('bob', { action: 'acceptRoleRequest', id: body.id });
  assert.equal(res.statusCode, 412);
  assert.equal(res.body.error, 'You already have 10 Peers.');
});
