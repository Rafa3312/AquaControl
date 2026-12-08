'use strict';

// Integración de alertas y modo sin conexión (Sprint 9) contra el emulador de
// Firestore: límite de una alerta por tipo cada 30 min, latidos, detección de
// "sin conexión" desde el servidor y reconexión. Se ejecuta con npm run test:rules.

const { test, before, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');

const functionsDir = path.join(__dirname, '..', 'functions');
const adminApp = require(path.join(functionsDir, 'node_modules', 'firebase-admin', 'lib', 'app'));
const { getFirestore, FieldValue } = require(path.join(functionsDir, 'node_modules', 'firebase-admin', 'lib', 'firestore'));
const { checkOffline, deliver, recordHeartbeat } = require(path.join(functionsDir, 'lib', 'deliver'));

const MIN = 60 * 1000;
const T0 = Date.parse('2026-10-28T12:00:00Z');
let db;
let pushes;

// Mensajería falsa: guarda lo que se enviaría por FCM
const getMessaging = () => ({
  sendEachForMulticast: async (m) => {
    pushes.push(m);
    return { successCount: m.tokens.length, responses: m.tokens.map(() => ({ success: true })) };
  },
});
const deps = (nowMs) => ({ db, FieldValue, getMessaging, nowMs });
const fail = (zone = 1) => ({ uid: 'u1', type: 'fail', zone, source: 'schedule' });

async function notifications(uid = 'u1') {
  return (await db.collection(`users/${uid}/notifications`).get()).docs.map((d) => d.data());
}

before(() => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST, 'Falta el emulador: usa npm run test:rules');
  adminApp.initializeApp({ projectId: 'demo-aquacontrol' }, 'deliver-test');
});

beforeEach(async () => {
  db = getFirestore(adminApp.getApp('deliver-test'));
  pushes = [];
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/demo-aquacontrol/databases/(default)/documents`, { method: 'DELETE' });
});

test('la falla se guarda con su severidad crítica y sin resolver', async () => {
  const result = await deliver(deps(T0), fail(), 'Jardín');

  assert.deepEqual(result, { stored: true, suppressed: false, sent: 0 });
  const [n] = await notifications();
  assert.equal(n.type, 'fail');
  assert.equal(n.level, 'critical');
  assert.equal(n.resolved, false);
  assert.equal(n.title, 'Falla en Jardín');
});

test('la misma falla se alerta una sola vez cada 30 minutos', async () => {
  await deliver(deps(T0), fail(), 'Jardín');
  const again = await deliver(deps(T0 + 5 * MIN), fail(), 'Jardín');
  const almost = await deliver(deps(T0 + 29 * MIN + 59_000), fail(), 'Jardín');

  assert.equal(again.suppressed, true);
  assert.equal(almost.suppressed, true);
  assert.equal((await notifications()).length, 1);

  const later = await deliver(deps(T0 + 30 * MIN), fail(), 'Jardín');
  assert.equal(later.stored, true);
  assert.equal((await notifications()).length, 2);
});

test('el límite es por tipo y por zona: otra zona u otro tipo sí avisan', async () => {
  await deliver(deps(T0), fail(1), 'Zona 1');
  const otherZone = await deliver(deps(T0 + MIN), fail(2), 'Zona 2');
  const otherType = await deliver(deps(T0 + MIN), { uid: 'u1', type: 'sensor', zone: 1 }, 'Zona 1');

  assert.equal(otherZone.stored, true);
  assert.equal(otherType.stored, true);
  assert.equal((await notifications()).length, 3);
});

test('los avisos normales de riego no se limitan', async () => {
  for (let i = 0; i < 3; i++) await deliver(deps(T0 + i * 1000), { uid: 'u1', type: 'start', zone: 1 }, 'Zona 1');
  assert.equal((await notifications()).length, 3);
});

test('con consentimiento, la falla sale por push con prioridad alta', async () => {
  await db.doc('users/u1').set({ notificationsEnabled: true });
  await db.doc('users/u1/fcmTokens/tkn-1').set({ platform: 'android' });

  const result = await deliver(deps(T0), fail(), 'Jardín');

  assert.equal(result.sent, 1);
  assert.equal(pushes[0].android.priority, 'high');
  assert.equal(pushes[0].data.type, 'fail');
});

test('sin consentimiento no se manda push, pero el aviso queda en la lista', async () => {
  await db.doc('users/u1/fcmTokens/tkn-1').set({ platform: 'android' });
  const result = await deliver(deps(T0), fail(), 'Jardín');
  assert.equal(result.sent, 0);
  assert.equal(pushes.length, 0);
  assert.equal((await notifications()).length, 1);
});

test('un latido registra al programador en línea', async () => {
  const result = await recordHeartbeat(deps(T0), { uid: 'u1', device: 'A1B2C3', rssi: -60, uptime: 120, firmware: '3.7' });

  assert.equal(result.reconnected, false);
  const status = (await db.doc('deviceStatus/u1').get()).data();
  assert.equal(status.lastSeenMs, T0);
  assert.equal(status.offline, false);
  assert.equal(status.rssi, -60);
});

test('sin latidos por 10 min se marca sin conexión y se avisa una sola vez', async () => {
  await recordHeartbeat(deps(T0), { uid: 'u1' });

  assert.equal(await checkOffline(deps(T0 + 9 * MIN + 59_000)), 0); // todavía no
  assert.equal(await checkOffline(deps(T0 + 10 * MIN)), 1); // límite exacto
  assert.equal(await checkOffline(deps(T0 + 15 * MIN)), 0); // ya avisado: no repite

  const list = await notifications();
  assert.equal(list.length, 1);
  assert.equal(list[0].type, 'offline');
  assert.equal(list[0].level, 'critical');
  assert.equal((await db.doc('deviceStatus/u1').get()).data().offline, true);
});

test('al volver el latido se avisa la reconexión y puede volver a alertar después', async () => {
  await recordHeartbeat(deps(T0), { uid: 'u1' });
  await checkOffline(deps(T0 + 11 * MIN));

  const back = await recordHeartbeat(deps(T0 + 12 * MIN), { uid: 'u1' });

  assert.equal(back.reconnected, true);
  assert.equal((await db.doc('deviceStatus/u1').get()).data().offline, false);
  const types = (await notifications()).map((n) => n.type).sort();
  assert.deepEqual(types, ['offline', 'online']);

  // Se cae otra vez pasada la ventana de 30 min: vuelve a alertar
  assert.equal(await checkOffline(deps(T0 + 12 * MIN + 31 * MIN)), 1);
  assert.equal((await notifications()).filter((n) => n.type === 'offline').length, 2);
});

test('si el Wi-Fi fluctúa (cae y vuelve en menos de 30 min) no se repiten las alertas de sin conexión', async () => {
  await recordHeartbeat(deps(T0), { uid: 'u1' });
  await checkOffline(deps(T0 + 11 * MIN));
  await recordHeartbeat(deps(T0 + 12 * MIN), { uid: 'u1' });

  // cae de nuevo a los 23 min: dentro de la ventana de 30 min del primer aviso
  await checkOffline(deps(T0 + 12 * MIN + 11 * MIN));

  assert.equal((await notifications()).filter((n) => n.type === 'offline').length, 1);
});

test('solo se vigilan los programadores que dejaron de reportarse', async () => {
  await recordHeartbeat(deps(T0), { uid: 'viejo' });
  await recordHeartbeat(deps(T0 + 9 * MIN), { uid: 'nuevo' });

  assert.equal(await checkOffline(deps(T0 + 11 * MIN)), 1);
  assert.equal((await notifications('viejo')).length, 1);
  assert.equal((await notifications('nuevo')).length, 0);
});
