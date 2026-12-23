'use strict';

const functions = require("@google-cloud/functions-framework");
const admin = require("firebase-admin");
const { badgeCountFor, withBadgeData, withBadgeAps } = require("./badge");

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

// Switch for server-composed alert pushes. false = the old silent background push (the app
// composes the banner locally), safe with any app build. Flip to true only once the build that
// skips its local banner when `aps.alert` is present is on every tester's phone; older builds
// would show two banners.
const ALERT_PUSH = true;

function json(res, status, obj) {
  res.status(status).set("Content-Type", "application/json").send(JSON.stringify(obj));
}

async function requireUid(req, res) {
  const header = req.get("Authorization") || "";
  const m = header.match(/^Bearer\s+(.+)$/);

  if (!m) {
    json(res, 401, { error: "Missing Authorization: Bearer <idToken>" });
    return null;
  }

  try {
    const decoded = await admin.auth().verifyIdToken(m[1]);
    return decoded.uid;
  } catch (e) {
    json(res, 401, { error: "Invalid Firebase ID token" });
    return null;
  }
}

async function areFriends(a, b) {
  const q1 = await db.collection("friendships")
    .where("requesterId", "==", a)
    .where("requesteeId", "==", b)
    .where("status", "==", "accepted")
    .limit(1)
    .get();

  if (!q1.empty) return true;

  const q2 = await db.collection("friendships")
    .where("requesterId", "==", b)
    .where("requesteeId", "==", a)
    .where("status", "==", "accepted")
    .limit(1)
    .get();

  return !q2.empty;
}

// Peers (2026-11-22): coach and trainee are gone from the app. A peer link is stored as a mutual
// coach + trainee link (each in the other's coachIds AND traineeIds), so lock auth, push fan-out,
// badge counts and account deletion work unchanged. New builds send role "peer"; builds before
// peers still send "coach" / "trainee", and every role is treated as peer.
const ROLES = new Set(["peer", "coach", "trainee"]);
const PEER_LIMIT = 10;

function requireRole(role, res) {
  if (ROLES.has(role)) return role;

  json(res, 400, { error: "Invalid role. Must be 'peer'." });
  return null;
}

/// Everyone linked to this user either way: coachIds ∪ traineeIds.
function peerIdsOf(settingsSnap) {
  if (!settingsSnap || !settingsSnap.exists) return new Set();
  const coachIds = settingsSnap.get("coachIds") || [];
  const traineeIds = settingsSnap.get("traineeIds") || [];
  return new Set([...coachIds, ...traineeIds]);
}

/// The four array entries that make two users peers (both arrays on both sides).
function peerLinkWrites(a, b, op) {
  const fv = admin.firestore.FieldValue;
  const f = op === "add" ? fv.arrayUnion : fv.arrayRemove;
  return [
    [settingsRef(a), { coachIds: f(b), traineeIds: f(b) }],
    [settingsRef(b), { coachIds: f(a), traineeIds: f(a) }],
  ];
}

function requestId(requesterId, targetId, role) {
  return `${requesterId}_${targetId}_${role}`;
}

function settingsRef(uid) {
  return db.collection("userSettings").doc(uid);
}

/// A relationship "X coaches Y" can have been created by either of two request docs:
///   { requesterId: X, targetId: Y, role: "coach"   }  -> X coaches Y
///   { requesterId: Y, targetId: X, role: "trainee" }  -> Y is trainee of X
/// Both must be cleared when the relationship ends, otherwise createRoleRequest
/// later rejects the same pair with ALREADY_ACCEPTED forever.
function roleRequestIdsForCoaching(coachUid, traineeUid) {
  return [
    requestId(coachUid, traineeUid, "coach"),
    requestId(traineeUid, coachUid, "trainee"),
  ];
}

/// Every request doc that could exist between two users, in either direction (peer requests and
/// the coach / trainee ones older builds create).
function roleRequestIdsBetween(a, b) {
  return [
    requestId(a, b, "peer"),
    requestId(b, a, "peer"),
    ...roleRequestIdsForCoaching(a, b),
    ...roleRequestIdsForCoaching(b, a),
  ];
}

/// A pending request from `from` to `to`, any role, or null. Lets "Add as Peer" accept the other
/// person's request instead of creating a second one.
async function pendingRequestBetween(from, to) {
  for (const role of ROLES) {
    const id = requestId(from, to, role);
    const snap = await db.collection("roleRequests").doc(id).get();
    if (snap.exists && snap.get("status") === "pending") return id;
  }
  return null;
}

/// Accepts a pending request (any role) as a peer link. Shared by acceptRoleRequest and by a
/// createRoleRequest that meets the other person's pending request. Returns { requesterId, role }.
async function acceptAsPeers(id, uid) {
  const ref = db.collection("roleRequests").doc(id);
  let requesterId = null;
  let role = null;

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new Error("NOT_FOUND");

    requesterId = snap.get("requesterId");
    const targetId = snap.get("targetId");
    role = snap.get("role");

    if (targetId !== uid) throw new Error("FORBIDDEN");
    if (snap.get("status") !== "pending") throw new Error("NOT_PENDING");
    if (!ROLES.has(role)) throw new Error("BAD_ROLE");
    if (!(await areFriends(requesterId, targetId))) throw new Error("NOT_FRIENDS");

    // Cap, counted before this link. Already peers (an old build's second role) doesn't count.
    const [mine, theirs] = await Promise.all([tx.get(settingsRef(uid)), tx.get(settingsRef(requesterId))]);
    const myPeers = peerIdsOf(mine);
    const theirPeers = peerIdsOf(theirs);
    if (!myPeers.has(requesterId) && myPeers.size >= PEER_LIMIT) throw new Error("PEER_LIMIT_SELF");
    if (!theirPeers.has(uid) && theirPeers.size >= PEER_LIMIT) throw new PeerLimitError(requesterId);

    for (const [docRef, data] of peerLinkWrites(uid, requesterId, "add")) {
      tx.set(docRef, data, { merge: true });
    }
    tx.update(ref, {
      status: "accepted",
      resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  const acceptorName = await getUserName(uid);
  const requesterToken = await getFcmToken(requesterId);
  await sendAlertPush(requesterToken, {
    type: "roleRequestAccepted",
    acceptorId: uid,
    acceptorName: acceptorName || "Your Friend",
    role,
  }, "Peer Request",
  `${fullName(acceptorName, "Your Friend")} accepted your Peer request! 🎉`,
  `roleAcc-${id}`, await badgeCountFor(db, requesterId));

  return { requesterId, role };
}

/// The other person is at the cap; carries their uid so the error can name them.
class PeerLimitError extends Error {
  constructor(otherId) {
    super("PEER_LIMIT_OTHER");
    this.otherId = otherId;
  }
}

const LOCKED_STATUSES = new Set(["cutOff", "snoozedLock"]);

/// Blocks removing one of your peers while you are shielded.
///
/// The shield lives in ManagedSettings on the trainee's device and survives the
/// relationship being deleted, so dropping your last coach while cut off does not
/// unlock you — it just deletes the only person who can release you, leaving you
/// locked until `intervalDidEnd` clears it at midnight.
async function assertNotRemovingCoachWhileLocked(uid, otherId) {
  const snap = await settingsRef(uid).get();
  if (!snap.exists) return;

  // `isTracking` false means pressure level Off, where a leftover cutOff status is stale.
  if (snap.get("isTracking") === false) return;
  if (!LOCKED_STATUSES.has(snap.get("traineeStatus"))) return;

  const coachIds = snap.get("coachIds") || [];
  if (coachIds.includes(otherId)) throw new Error("LOCKED_BY_COACH");
}

async function getUserName(uid) {
  try {
    const snap = await db.collection("users").doc(uid).get();
    return snap.exists ? (snap.get("name") || null) : null;
  } catch (e) {
    return null;
  }
}

async function getFcmToken(uid) {
  try {
    const snap = await db.collection("users").doc(uid).get();
    const token = snap.exists ? snap.get("fcmToken") : null;
    return typeof token === "string" && token.trim() ? token : null;
  } catch (e) {
    return null;
  }
}

/// `badge` (both helpers) is the recipient's app icon total from badge.js, or null to leave it.
async function sendDataPush(token, data, badge = null) {
  if (!token) return;

  try {
    await admin.messaging().send({
      token,
      data: withBadgeData(data, badge),
      apns: {
        headers: {
          "apns-priority": "5",
          "apns-push-type": "background",
        },
        payload: {
          aps: { "content-available": 1 },
        },
      },
    });
  } catch (e) {
    console.error("FCM send error:", e);
  }
}

/// APNs rejects the whole push when `apns-collapse-id` is over 64 bytes, and a role request's id
/// (`requester_target_role`, two 28-character uids) makes `roleReq-<id>` about 73. Long ids are
/// replaced by a hash: still one stable id per request, so a resend replaces the banner as before.
function apnsCollapseId(id) {
  const value = String(id);
  if (Buffer.byteLength(value) <= 64) return value;
  return require("crypto").createHash("sha256").update(value).digest("hex"); // 64 hex chars
}

/// User-visible push: iOS shows the banner itself, even when the app is force-quit. `data` keeps
/// the same keys as the silent push so the app's handler still runs its side effects (the
/// content-available wake) and can skip its own local banner. Falls back to `sendDataPush` while
/// ALERT_PUSH is off.
async function sendAlertPush(token, data, title, body, collapseId, badge = null) {
  if (!ALERT_PUSH) return sendDataPush(token, data, badge);
  if (!token) return;

  try {
    await admin.messaging().send({
      token,
      data: withBadgeData(data, badge),
      apns: {
        headers: {
          "apns-priority": "10",
          "apns-push-type": "alert",
          "apns-collapse-id": apnsCollapseId(collapseId),
          "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
        },
        payload: {
          aps: withBadgeAps({
            alert: { title, body },
            sound: "default",
            "content-available": 1,
            // Wakes the app's notification service extension, which saves it to today's feed.
            "mutable-content": 1,
          }, badge),
        },
      },
    });
  } catch (e) {
    console.error("FCM alert send error:", e);
  }
}

/// The person's name as stored (first and last), for naming them in request notifications.
function fullName(name, fallback) {
  const full = String(name || "").trim().replace(/\s+/g, " ");
  return full || fallback;
}

/// Silent nudge so the other device drops coachIds/traineeIds entries that this
/// request just deleted. Deliberately produces no user-visible alert.
async function sendRelationshipsChanged(uid) {
  await sendDataPush(await getFcmToken(uid), { type: "relationshipsChanged" }, await badgeCountFor(db, uid));
}

/// True when the requester's relationship arrays actually back an "accepted" request
/// doc. Used to detect a stale `accepted` doc whose relationship was already removed
/// (or was never mirrored into the arrays), so createRoleRequest can self-heal instead
/// of rejecting the pair forever with ALREADY_ACCEPTED.
/// Every role is a peer link now, so any link between the two backs it.
function acceptedRelationshipHolds(mySettingsSnap, targetId) {
  return peerIdsOf(mySettingsSnap).has(targetId);
}

/// Every friendship doc between the pair, split by direction (any status). Reads through `tx`
/// when given, so sendFriendRequest can decide and write atomically.
async function friendshipDocsBetween(a, b, tx) {
  const fromA = db.collection("friendships")
    .where("requesterId", "==", a)
    .where("requesteeId", "==", b);
  const fromB = db.collection("friendships")
    .where("requesterId", "==", b)
    .where("requesteeId", "==", a);
  const [snapA, snapB] = await Promise.all(
    tx ? [tx.get(fromA), tx.get(fromB)] : [fromA.get(), fromB.get()]
  );
  return { outgoing: snapA.docs, incoming: snapB.docs };
}

/// Tells `requesterId` that `acceptorId` accepted their friend request.
async function sendFriendAcceptedPush(requesterId, acceptorId, acceptorName, friendshipId) {
  await sendAlertPush(await getFcmToken(requesterId), {
    type: "friendRequestAccepted",
    acceptorId,
    acceptorName: acceptorName || "Your Friend",
    friendshipId,
  }, "Friend Request",
  `${fullName(acceptorName, "Your Friend")} accepted your Friend request! 🎉`,
  `friendAcc-${friendshipId}`, await badgeCountFor(db, requesterId));
}

functions.http("roleRequests", async (req, res) => {
  res.set("Access-Control-Allow-Origin", "*");
  res.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
  res.set("Access-Control-Allow-Methods", "POST, OPTIONS");

  if (req.method === "OPTIONS") return res.status(204).send("");
  if (req.method !== "POST") return json(res, 405, { error: "POST only" });

  const uid = await requireUid(req, res);
  if (!uid) return;

  const action = req.body && req.body.action;
  if (!action) return json(res, 400, { error: "Missing action" });

  try {
    if (action === "createRoleRequest") {
      const targetId = String(req.body.targetId || "");
      const role = requireRole(req.body.role, res);
      if (!role) return;

      if (!targetId) return json(res, 400, { error: "targetId is required" });
      if (targetId === uid) return json(res, 400, { error: "Cannot request yourself" });

      if (!(await areFriends(uid, targetId))) {
        return json(res, 412, { error: "Role requests require an accepted friendship" });
      }

      // They already asked: adding them accepts theirs.
      const theirs = await pendingRequestBetween(targetId, uid);
      if (theirs) {
        await acceptAsPeers(theirs, uid);
        return json(res, 200, { id: theirs, accepted: true });
      }

      const [mySnap, targetSnap] = await Promise.all([settingsRef(uid).get(), settingsRef(targetId).get()]);
      const myPeers = peerIdsOf(mySnap);
      if (myPeers.has(targetId)) throw new Error("ALREADY_ACCEPTED");
      if (myPeers.size >= PEER_LIMIT) throw new Error("PEER_LIMIT_SELF");
      if (peerIdsOf(targetSnap).size >= PEER_LIMIT) throw new PeerLimitError(targetId);

      const id = requestId(uid, targetId, role);
      const ref = db.collection("roleRequests").doc(id);

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);

        if (snap.exists) {
          const status = snap.get("status");
          if (status === "pending") throw new Error("ALREADY_PENDING");
          if (status === "accepted") {
            // Self-heal: only reject if the relationship arrays actually back this
            // "accepted" doc. A leftover doc whose relationship was already removed
            // (legacy data, account-deletion paths, or any array/ledger drift) would
            // otherwise block this pair+role forever. Reads stay before the write below,
            // as Firestore transactions require.
            const mySnap = await tx.get(settingsRef(uid));
            if (acceptedRelationshipHolds(mySnap, targetId)) {
              throw new Error("ALREADY_ACCEPTED");
            }
            // else: stale doc — fall through and overwrite it with a fresh pending request.
          }
          // "declined" / "cancelled" also fall through to overwrite (unchanged behavior).
        }

        tx.set(ref, {
          requesterId: uid,
          targetId,
          role,
          status: "pending",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          resolvedAt: null,
        }, { merge: false });
      });

      const requesterName = await getUserName(uid);
      const targetToken = await getFcmToken(targetId);

      await sendAlertPush(targetToken, {
        type: "roleRequestReceived",
        requesterId: uid,
        requesterName: requesterName || "Someone",
        role,
      }, "Peer Request",
      `${fullName(requesterName, "Someone")} wants to be your Peer. 🤝`,
      `roleReq-${id}`, await badgeCountFor(db, targetId));

      return json(res, 200, { id });
    }

    if (action === "acceptRoleRequest") {
      const id = String(req.body.id || "");
      if (!id) return json(res, 400, { error: "id is required" });

      await acceptAsPeers(id, uid);
      return json(res, 200, { ok: true });
    }

    if (action === "declineRoleRequest") {
      const id = String(req.body.id || "");
      if (!id) return json(res, 400, { error: "id is required" });

      const ref = db.collection("roleRequests").doc(id);

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new Error("NOT_FOUND");

        if (snap.get("targetId") !== uid) throw new Error("FORBIDDEN");
        if (snap.get("status") !== "pending") throw new Error("NOT_PENDING");

        tx.update(ref, {
          status: "declined",
          resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });

      return json(res, 200, { ok: true });
    }

    if (action === "cancelRoleRequest") {
      const id = String(req.body.id || "");
      if (!id) return json(res, 400, { error: "id is required" });

      const ref = db.collection("roleRequests").doc(id);

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new Error("NOT_FOUND");

        if (snap.get("requesterId") !== uid) throw new Error("FORBIDDEN");
        if (snap.get("status") !== "pending") throw new Error("NOT_PENDING");

        tx.update(ref, {
          status: "cancelled",
          resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });

      return json(res, 200, { ok: true });
    }

    // ---- Friend requests ------------------------------------------------------------------
    // Moved server-side from direct client writes so the other person gets a push even when
    // their app is closed, and so requests are deduped (the old client write had no guard).

    if (action === "sendFriendRequest") {
      const targetId = String(req.body.targetId || "");
      if (!targetId) return json(res, 400, { error: "targetId is required" });
      if (targetId === uid) return json(res, 400, { error: "You cannot add yourself." });

      const targetUser = await db.collection("users").doc(targetId).get();
      if (!targetUser.exists) throw new Error("USER_NOT_FOUND");

      // { id, status: "pending" | "accepted", isNew }. Reassigned on every transaction attempt.
      let result = null;

      await db.runTransaction(async (tx) => {
        const { outgoing, incoming } = await friendshipDocsBetween(uid, targetId, tx);

        if ([...outgoing, ...incoming].some((d) => d.get("status") === "accepted")) {
          throw new Error("ALREADY_FRIENDS");
        }

        // They already asked us: sending one back is an accept, not a second pending doc.
        const theirs = incoming.find((d) => d.get("status") === "pending");
        if (theirs) {
          tx.update(theirs.ref, {
            status: "accepted",
            acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          result = { id: theirs.id, status: "accepted", isNew: true };
          return;
        }

        // Ours is already out: idempotent, no new doc and no second push.
        const mine = outgoing.find((d) => d.get("status") === "pending");
        if (mine) {
          result = { id: mine.id, status: "pending", isNew: false };
          return;
        }

        const ref = db.collection("friendships").doc();
        tx.set(ref, {
          id: ref.id, // the app's Friendship model decodes `id` from the document body
          requesterId: uid,
          requesteeId: targetId,
          status: "pending",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        result = { id: ref.id, status: "pending", isNew: true };
      });

      if (result.isNew) {
        const myName = await getUserName(uid);
        if (result.status === "pending") {
          await sendAlertPush(await getFcmToken(targetId), {
            type: "friendRequestReceived",
            requesterId: uid,
            requesterName: myName || "Someone",
            friendshipId: result.id,
          }, "Friend Request",
          `${fullName(myName, "Someone")} sent you a Friend request. 👋`,
          `friendReq-${result.id}`, await badgeCountFor(db, targetId));
        } else {
          await sendFriendAcceptedPush(targetId, uid, myName, result.id);
        }
      }

      return json(res, 200, { id: result.id, status: result.status });
    }

    if (action === "acceptFriendRequest") {
      const id = String(req.body.id || "");
      if (!id) return json(res, 400, { error: "id is required" });

      const ref = db.collection("friendships").doc(id);
      let requesterId = null;
      let justAccepted = false;

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new Error("NOT_FOUND");
        if (snap.get("requesteeId") !== uid) throw new Error("FORBIDDEN");

        requesterId = snap.get("requesterId");
        const status = snap.get("status");
        justAccepted = false;
        if (status === "accepted") return; // double tap: already done, no second push
        if (status !== "pending") throw new Error("NOT_PENDING");

        tx.update(ref, {
          status: "accepted",
          acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        justAccepted = true;
      });

      if (justAccepted) {
        await sendFriendAcceptedPush(requesterId, uid, await getUserName(uid), id);
      }

      return json(res, 200, { ok: true });
    }

    // Decline (the person asked) and cancel (the person asking) both delete the pending doc,
    // as the client did before. A doc that's already gone counts as done, so a double tap
    // never shows an error.
    if (action === "declineFriendRequest" || action === "cancelFriendRequest") {
      const id = String(req.body.id || "");
      if (!id) return json(res, 400, { error: "id is required" });

      const partyField = action === "declineFriendRequest" ? "requesteeId" : "requesterId";
      const ref = db.collection("friendships").doc(id);

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return;
        if (snap.get(partyField) !== uid) throw new Error("FORBIDDEN");
        if (snap.get("status") !== "pending") throw new Error("NOT_PENDING");
        tx.delete(ref);
      });

      return json(res, 200, { ok: true });
    }

    if (action === "removeRoleRelationship") {
      // Ends the peer link, both directions, whatever role an older build sends.
      const otherId = String(req.body.otherId || "");
      if (req.body.role !== undefined && !requireRole(req.body.role, res)) return;

      if (!otherId) return json(res, 400, { error: "otherId is required" });
      if (otherId === uid) return json(res, 400, { error: "Cannot remove yourself" });

      if (!(await areFriends(uid, otherId))) {
        return json(res, 412, { error: "Must be Friends to remove relationship" });
      }

      await assertNotRemovingCoachWhileLocked(uid, otherId);

      const batch = db.batch();
      for (const [docRef, data] of peerLinkWrites(uid, otherId, "remove")) {
        batch.set(docRef, data, { merge: true });
      }
      // Without this the pair can never re-request: createRoleRequest would see the leftover
      // "accepted" doc.
      for (const id of roleRequestIdsBetween(uid, otherId)) {
        batch.delete(db.collection("roleRequests").doc(id));
      }

      await batch.commit();
      await sendRelationshipsChanged(otherId);

      return json(res, 200, { ok: true });
    }

    if (action === "unfriend") {
      const otherId = String(req.body.otherId || "");
      if (!otherId) return json(res, 400, { error: "otherId is required" });
      if (otherId === uid) return json(res, 400, { error: "Cannot unfriend yourself" });

      await assertNotRemovingCoachWhileLocked(uid, otherId);

      // Every friendship doc between the pair, in both directions and at any status.
      // sendFriendRequest does not dedupe, so A->B and B->A can both exist, and a
      // stale pending doc left behind would let the pair re-appear as "Pending".
      const [outgoing, incoming] = await Promise.all([
        db.collection("friendships")
          .where("requesterId", "==", uid)
          .where("requesteeId", "==", otherId)
          .get(),
        db.collection("friendships")
          .where("requesterId", "==", otherId)
          .where("requesteeId", "==", uid)
          .get(),
      ]);

      const batch = db.batch();

      for (const doc of outgoing.docs) batch.delete(doc.ref);
      for (const doc of incoming.docs) batch.delete(doc.ref);

      for (const id of roleRequestIdsBetween(uid, otherId)) {
        batch.delete(db.collection("roleRequests").doc(id));
      }

      // Unconditional removal in both directions: idempotent, and it self-heals
      // pairs whose arrays already drifted out of sync.
      batch.set(settingsRef(uid), {
        coachIds: admin.firestore.FieldValue.arrayRemove(otherId),
        traineeIds: admin.firestore.FieldValue.arrayRemove(otherId),
      }, { merge: true });

      batch.set(settingsRef(otherId), {
        coachIds: admin.firestore.FieldValue.arrayRemove(uid),
        traineeIds: admin.firestore.FieldValue.arrayRemove(uid),
      }, { merge: true });

      await batch.commit();
      await sendRelationshipsChanged(otherId);

      // Deliberately succeeds even when nothing was found: unfriend has to work on
      // half-broken data, and the client treats 200 as "you are not friends anymore".
      return json(res, 200, {
        ok: true,
        removedFriendships: outgoing.size + incoming.size,
      });
    }

    return json(res, 400, { error: `Unknown action: ${action}` });
  } catch (e) {
    const msg = String(e && e.message ? e.message : "");

    if (msg === "ALREADY_PENDING") return json(res, 409, { error: "Request already pending" });
    if (msg === "ALREADY_ACCEPTED") return json(res, 409, { error: "Request already accepted" });
    if (msg === "NOT_FOUND") return json(res, 404, { error: "Not found" });
    if (msg === "FORBIDDEN") return json(res, 403, { error: "Forbidden" });
    if (msg === "NOT_PENDING") return json(res, 412, { error: "Not pending" });
    if (msg === "NOT_FRIENDS") return json(res, 412, { error: "Not Friends" });
    if (msg === "ALREADY_FRIENDS") return json(res, 409, { error: "You're already Friends." });
    if (msg === "USER_NOT_FOUND") return json(res, 404, { error: "No user found." });
    if (msg === "LOCKED_BY_COACH") {
      return json(res, 412, { error: "You can't remove a Peer while your apps are locked." });
    }
    if (msg === "PEER_LIMIT_SELF") {
      return json(res, 412, { error: `You already have ${PEER_LIMIT} Peers.` });
    }
    if (msg === "PEER_LIMIT_OTHER") {
      const name = String((await getUserName(e.otherId)) || "").trim().split(/\s+/)[0];
      return json(res, 412, { error: `${name || "They"} already ${name ? "has" : "have"} ${PEER_LIMIT} Peers.` });
    }

    console.error("roleRequests unhandled error:", e);
    return json(res, 500, { error: "Internal error" });
  }
});