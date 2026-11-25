'use strict';

const assert = require('node:assert');
const test = require('node:test');
const { planRecipients, buildMessage } = require('./broadcast_push.js');

test('skips users without a token and duplicate tokens', () => {
  const users = [
    { uid: 'a', name: 'Alex', fcmToken: 't1' },
    { uid: 'b', name: 'Sam', fcmToken: '' },
    { uid: 'c', name: 'Kim' },
    { uid: 'd', name: 'Lee', fcmToken: 't1' },
    { uid: 'e', name: 'Jo', fcmToken: ' t2 ' },
  ];
  assert.deepStrictEqual(planRecipients(users).map((r) => r.uid), ['a', 'e']);
  assert.strictEqual(planRecipients(users)[1].token, 't2');
});

test('--only limits recipients', () => {
  const users = [
    { uid: 'a', fcmToken: 't1' },
    { uid: 'b', fcmToken: 't2' },
  ];
  assert.deepStrictEqual(planRecipients(users, new Set(['b'])).map((r) => r.uid), ['b']);
});

test('message is a plain alert push', () => {
  const m = buildMessage('tok', 'Hi', 'There');
  assert.strictEqual(m.token, 'tok');
  assert.deepStrictEqual(m.apns.payload.aps.alert, { title: 'Hi', body: 'There' });
  assert.strictEqual(m.apns.headers['apns-push-type'], 'alert');
  assert.strictEqual(m.apns.payload.aps['mutable-content'], undefined);
});
