'use strict';

// Entrega de avisos y vigilancia de la conexión (Sprint 9). Las dependencias
// de Firebase se reciben como parámetros para probarlo contra el emulador.

const { buildMessage, defaultZoneName, STALE_TOKEN_CODES } = require('./notifications');
const {
  FAULT_TYPES,
  OFFLINE_AFTER_MS,
  alertKey,
  alertLevel,
  isReconnect,
  offlineDecision,
  shouldAlert,
} = require('./alerts');

/**
 * Guarda un aviso en users/{uid}/notifications y, si el usuario dio su
 * consentimiento, lo manda por push. Las fallas se limitan a una por tipo y
 * zona cada 30 min (users/{uid}/alertState/{tipo_zona}).
 *
 * Devuelve { stored, suppressed, sent }.
 */
async function deliver({ db, FieldValue, getMessaging, nowMs = Date.now() }, event, zoneName) {
  const name = zoneName ?? defaultZoneName(event.zone);

  if (FAULT_TYPES.includes(event.type)) {
    const stateRef = db.doc(`users/${event.uid}/alertState/${alertKey(event.type, event.zone)}`);
    const allowed = await db.runTransaction(async (tx) => {
      const last = (await tx.get(stateRef)).get('lastAtMs');
      if (!shouldAlert(event.type, last, nowMs)) return false;
      tx.set(stateRef, { lastAtMs: nowMs, type: event.type, zone: event.zone });
      return true;
    });
    if (!allowed) return { stored: false, suppressed: true, sent: 0 };
  }

  const message = buildMessage(event, name);
  await db.collection(`users/${event.uid}/notifications`).add({
    type: event.type,
    zone: event.zone,
    zoneName: name,
    source: event.source ?? 'schedule',
    minutes: event.minutes ?? null,
    moisture: event.moisture ?? null,
    threshold: event.threshold ?? null,
    title: message.title,
    body: message.body,
    severity: message.severity,
    level: alertLevel(event.type),
    resolved: false,
    createdAt: FieldValue.serverTimestamp(),
  });

  let sent = 0;
  const user = await db.doc(`users/${event.uid}`).get();
  if (user.get('notificationsEnabled') === true) {
    const snapshot = await db.collection(`users/${event.uid}/fcmTokens`).get();
    const tokens = snapshot.docs.map((d) => d.id);
    if (tokens.length > 0) {
      const response = await getMessaging().sendEachForMulticast({
        tokens,
        notification: { title: message.title, body: message.body },
        data: { type: event.type, zone: String(event.zone) },
        android: { priority: message.severity === 'error' ? 'high' : 'normal' },
      });
      sent = response.successCount;

      const stale = response.responses
        .map((r, i) => (!r.success && STALE_TOKEN_CODES.includes(r.error?.code) ? tokens[i] : null))
        .filter(Boolean);
      await Promise.all(stale.map((t) => db.doc(`users/${event.uid}/fcmTokens/${t}`).delete()));
    }
  }
  return { stored: true, suppressed: false, sent };
}

/**
 * Registra un latido del programador en deviceStatus/{uid}. Si estaba marcado
 * sin conexión, avisa que se reconectó. Devuelve { reconnected }.
 */
async function recordHeartbeat(deps, heartbeat) {
  const { db, FieldValue, nowMs = Date.now() } = deps;
  const ref = db.doc(`deviceStatus/${heartbeat.uid}`);
  const previous = (await ref.get()).data();
  const reconnected = isReconnect(previous);

  await ref.set({
    lastSeenMs: nowMs,
    lastSeen: FieldValue.serverTimestamp(),
    offline: false,
    device: heartbeat.device ?? null,
    rssi: heartbeat.rssi ?? null,
    uptime: heartbeat.uptime ?? null,
    firmware: heartbeat.firmware ?? null,
  }, { merge: true });

  if (reconnected) {
    await deliver(deps, { uid: heartbeat.uid, type: 'online', zone: 0, source: 'schedule' }, 'Programador');
  }
  return { reconnected };
}

/**
 * Revisa los latidos (cada 5 min): marca como sin conexión a quien lleva más
 * de 10 min sin reportarse y avisa una sola vez hasta que vuelva. Devuelve
 * cuántos programadores se marcaron.
 */
async function checkOffline(deps) {
  const { db, FieldValue, nowMs = Date.now() } = deps;
  const stale = await db.collection('deviceStatus')
    .where('lastSeenMs', '<=', nowMs - OFFLINE_AFTER_MS)
    .get();

  let marked = 0;
  for (const doc of stale.docs) {
    if (offlineDecision(doc.data(), nowMs) !== 'offline') continue;
    await doc.ref.set({ offline: true, offlineAt: FieldValue.serverTimestamp() }, { merge: true });
    await deliver(deps, { uid: doc.id, type: 'offline', zone: 0, source: 'schedule' }, 'Programador');
    marked += 1;
  }
  return marked;
}

module.exports = { checkOffline, deliver, recordHeartbeat };
