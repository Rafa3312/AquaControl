'use strict';

// Reglas de acceso compartido, respaldo y "Mis datos" (Sprint 10) contra el
// emulador. Acción de mejora del Sprint 9: reglas para invitados en el CI —
// el invitado solo controla el programador y no ve ni cambia los datos de la
// cuenta del dueño.

const { test, before, after, beforeEach } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, deleteDoc, getDocs, collection, collectionGroup, query, where,
} = require('firebase/firestore');

const TOKEN = 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d';
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aquacontrol-share',
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'devices/alicia'), { uid: 'alicia', token: TOKEN, ip: '192.168.1.50' });
    await setDoc(doc(db, 'users/alicia/zones/1'), { name: 'Jardín' });
    await setDoc(doc(db, 'users/alicia/notifications/n1'), { type: 'fail', zone: 1 });
    await setDoc(doc(db, 'users/alicia/history/h1'), { zone: 1, outcome: 'done', seconds: 600 });
    await setDoc(doc(db, 'users/alicia/dailyStats/2026-11-02'), { date: '2026-11-02' });
    await setDoc(doc(db, 'users/alicia/backups/b1'), { schemaVersion: 2, schedules: [], zones: [], preferences: {} });
    await setDoc(doc(db, 'deviceStatus/alicia'), { lastSeenMs: 1, offline: false });
    await setDoc(doc(db, 'users/alicia/alertState/fail_1'), { lastAtMs: 1 });
    // Beto tiene una invitación PENDIENTE; Carla, una ACTIVA
    await setDoc(doc(db, 'users/alicia/shares/beto@ejemplo.com'), {
      email: 'beto@ejemplo.com', status: 'pending', role: 'control', ownerName: 'Alicia',
    });
    await setDoc(doc(db, 'users/alicia/shares/carla@ejemplo.com'), {
      email: 'carla@ejemplo.com', status: 'active', role: 'control', ownerName: 'Alicia', guestUid: 'carla',
    });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const asUser = (uid, email, verified = true) =>
  env.authenticatedContext(uid, { email, email_verified: verified }).firestore();
const alicia = () => asUser('alicia', 'alicia@ejemplo.com');
const beto = () => asUser('beto', 'beto@ejemplo.com');
const carla = () => asUser('carla', 'carla@ejemplo.com');

const invite = (email, extra = {}) => ({
  email, status: 'pending', role: 'control', ownerName: 'Alicia', ...extra,
});

// ── El dueño invita y revoca ──────────────────────────────────────────────────
test('el dueño invita a alguien (pendiente, solo control)', async () => {
  await assertSucceeds(setDoc(doc(alicia(), 'users/alicia/shares/dani@ejemplo.com'), invite('dani@ejemplo.com')));
});

test('no se puede invitar con un estado activo, otro rol o campos extra', async () => {
  const db = alicia();
  await assertFails(setDoc(doc(db, 'users/alicia/shares/dani@ejemplo.com'), invite('dani@ejemplo.com', { status: 'active' })));
  await assertFails(setDoc(doc(db, 'users/alicia/shares/dani@ejemplo.com'), invite('dani@ejemplo.com', { role: 'admin' })));
  await assertFails(setDoc(doc(db, 'users/alicia/shares/dani@ejemplo.com'), invite('dani@ejemplo.com', { guestUid: 'dani' })));
});

test('el identificador debe ser el correo en minúsculas y coincidir con el campo', async () => {
  const db = alicia();
  await assertFails(setDoc(doc(db, 'users/alicia/shares/Dani@Ejemplo.com'), invite('Dani@Ejemplo.com')));
  await assertFails(setDoc(doc(db, 'users/alicia/shares/dani@ejemplo.com'), invite('otro@ejemplo.com')));
});

test('no puedes invitarte a ti mismo', async () => {
  await assertFails(setDoc(doc(alicia(), 'users/alicia/shares/alicia@ejemplo.com'), invite('alicia@ejemplo.com')));
});

test('otra persona no puede invitar en la cuenta de Alicia', async () => {
  await assertFails(setDoc(doc(beto(), 'users/alicia/shares/dani@ejemplo.com'), invite('dani@ejemplo.com')));
});

test('el dueño ve a quién invitó y revoca el acceso', async () => {
  const db = alicia();
  await assertSucceeds(getDocs(collection(db, 'users/alicia/shares')));
  await assertSucceeds(deleteDoc(doc(db, 'users/alicia/shares/carla@ejemplo.com')));
});

test('un invitado no puede revocar a otro ni listar los accesos de la cuenta', async () => {
  await assertFails(deleteDoc(doc(carla(), 'users/alicia/shares/beto@ejemplo.com')));
  await assertFails(getDocs(collection(carla(), 'users/alicia/shares')));
});

// ── El invitado acepta ────────────────────────────────────────────────────────
test('el invitado con correo verificado acepta su invitación', async () => {
  await assertSucceeds(updateDoc(doc(beto(), 'users/alicia/shares/beto@ejemplo.com'), {
    status: 'active', acceptedAt: new Date(), guestUid: 'beto',
  }));
});

test('con el correo sin verificar no se puede aceptar (nadie se hace pasar por otro)', async () => {
  const db = asUser('beto', 'beto@ejemplo.com', false);
  await assertFails(updateDoc(doc(db, 'users/alicia/shares/beto@ejemplo.com'), { status: 'active', guestUid: 'beto' }));
});

test('otro correo no puede aceptar la invitación de Beto', async () => {
  await assertFails(updateDoc(doc(carla(), 'users/alicia/shares/beto@ejemplo.com'), { status: 'active', guestUid: 'carla' }));
});

test('al aceptar solo cambian status, acceptedAt y guestUid', async () => {
  const ref = doc(beto(), 'users/alicia/shares/beto@ejemplo.com');
  await assertFails(updateDoc(ref, { status: 'active', guestUid: 'beto', role: 'admin' }));
  await assertFails(updateDoc(ref, { status: 'active', guestUid: 'otro' }));
  await assertFails(updateDoc(ref, { status: 'pending', guestUid: 'beto' }));
});

test('una invitación ya activa no se puede volver a editar', async () => {
  await assertFails(updateDoc(doc(carla(), 'users/alicia/shares/carla@ejemplo.com'), { status: 'active', guestUid: 'carla' }));
});

test('el invitado busca sus invitaciones por su correo verificado', async () => {
  const q = query(collectionGroup(beto(), 'shares'), where('email', '==', 'beto@ejemplo.com'));
  const snap = await assertSucceeds(getDocs(q));
  if (snap.size !== 1) throw new Error(`se esperaba 1 invitación y hubo ${snap.size}`);
});

test('no puede buscar las invitaciones de otro correo ni con el correo sin verificar', async () => {
  const other = query(collectionGroup(beto(), 'shares'), where('email', '==', 'carla@ejemplo.com'));
  await assertFails(getDocs(other));
  const unverified = asUser('beto', 'beto@ejemplo.com', false);
  const mine = query(collectionGroup(unverified, 'shares'), where('email', '==', 'beto@ejemplo.com'));
  await assertFails(getDocs(mine));
});

test('el invitado puede dejar de usar el programador (borra su acceso)', async () => {
  await assertSucceeds(deleteDoc(doc(carla(), 'users/alicia/shares/carla@ejemplo.com')));
});

// ── Lo que el invitado puede y no puede ver ───────────────────────────────────
test('el invitado activo lee el token del programador del dueño', async () => {
  await assertSucceeds(getDoc(doc(carla(), 'devices/alicia')));
});

test('con la invitación pendiente, sin verificar, revocada o sin invitación NO lee el token', async () => {
  await assertFails(getDoc(doc(beto(), 'devices/alicia'))); // pendiente
  await assertFails(getDoc(doc(asUser('carla', 'carla@ejemplo.com', false), 'devices/alicia'))); // sin verificar
  await assertFails(getDoc(doc(asUser('dani', 'dani@ejemplo.com'), 'devices/alicia'))); // sin invitación
  await assertFails(getDoc(doc(as('intruso'), 'devices/alicia'))); // sin correo
  await env.withSecurityRulesDisabled(async (ctx) => {
    await deleteDoc(doc(ctx.firestore(), 'users/alicia/shares/carla@ejemplo.com'));
  });
  await assertFails(getDoc(doc(carla(), 'devices/alicia'))); // revocada
});

test('el invitado no cambia ni borra la vinculación del dueño', async () => {
  await assertFails(setDoc(doc(carla(), 'devices/alicia'), { uid: 'alicia', token: 'x'.repeat(40) }));
  await assertFails(deleteDoc(doc(carla(), 'devices/alicia')));
});

test('el invitado no ve ni cambia los datos de la cuenta del dueño', async () => {
  const db = carla();
  await assertFails(getDoc(doc(db, 'users/alicia/zones/1')));
  await assertFails(getDoc(doc(db, 'users/alicia/notifications/n1')));
  await assertFails(getDoc(doc(db, 'users/alicia/history/h1')));
  await assertFails(getDoc(doc(db, 'users/alicia/dailyStats/2026-11-02')));
  await assertFails(getDoc(doc(db, 'users/alicia/backups/b1')));
  await assertFails(getDoc(doc(db, 'deviceStatus/alicia')));
  await assertFails(setDoc(doc(db, 'users/alicia/zones/1'), { name: 'Hackeado' }));
  await assertFails(setDoc(doc(db, 'users/alicia'), { notificationsEnabled: false }));
  await assertFails(deleteDoc(doc(db, 'users/alicia/notifications/n1')));
});

// ── Respaldos ─────────────────────────────────────────────────────────────────
const backup = (extra = {}) => ({ schemaVersion: 2, createdAt: new Date(), schedules: [], zones: [], preferences: {}, ...extra });

test('el dueño crea, lee y borra sus respaldos', async () => {
  const db = alicia();
  await assertSucceeds(setDoc(doc(db, 'users/alicia/backups/b2'), backup()));
  await assertSucceeds(getDoc(doc(db, 'users/alicia/backups/b2')));
  await assertSucceeds(deleteDoc(doc(db, 'users/alicia/backups/b2')));
});

test('un respaldo no se edita y no admite datos fuera de formato', async () => {
  const db = alicia();
  await assertFails(updateDoc(doc(db, 'users/alicia/backups/b1'), { schemaVersion: 1 }));
  await assertFails(setDoc(doc(db, 'users/alicia/backups/b3'), backup({ schemaVersion: 3 })));
  await assertFails(setDoc(doc(db, 'users/alicia/backups/b3'), backup({ schedules: Array(11).fill({}) })));
  await assertFails(setDoc(doc(db, 'users/alicia/backups/b3'), backup({ zones: [{}, {}, {}] })));
  await assertFails(setDoc(doc(db, 'users/alicia/backups/b3'), backup({ rol: 'admin' })));
  await assertFails(setDoc(doc(db, 'users/alicia/backups/b3'), backup({ preferences: 'texto' })));
});

test('el respaldo admite el máximo de 10 programaciones y los de la versión 1', async () => {
  const db = alicia();
  await assertSucceeds(setDoc(doc(db, 'users/alicia/backups/b4'), backup({ schedules: Array(10).fill({ id: 'x' }) })));
  await assertSucceeds(setDoc(doc(db, 'users/alicia/backups/b5'), backup({ schemaVersion: 1 })));
});

test('otra persona no lee ni borra los respaldos de Alicia', async () => {
  await assertFails(getDoc(doc(beto(), 'users/alicia/backups/b1')));
  await assertFails(deleteDoc(doc(beto(), 'users/alicia/backups/b1')));
});

// ── Mis datos: eliminar la cuenta ─────────────────────────────────────────────
test('el dueño puede borrar todos sus datos (eliminar la cuenta)', async () => {
  const db = alicia();
  for (const p of [
    'users/alicia/history/h1',
    'users/alicia/dailyStats/2026-11-02',
    'users/alicia/alertState/fail_1',
    'users/alicia/notifications/n1',
    'users/alicia/zones/1',
    'deviceStatus/alicia',
    'devices/alicia',
  ]) {
    await assertSucceeds(deleteDoc(doc(db, p)));
  }
});

test('borrar es lo único que el dueño puede hacer con el historial: seguir sin crearlo o editarlo', async () => {
  const db = alicia();
  await assertFails(setDoc(doc(db, 'users/alicia/history/h9'), { zone: 1 }));
  await assertFails(updateDoc(doc(db, 'users/alicia/history/h1'), { seconds: 1 }));
  await assertFails(getDoc(doc(db, 'users/alicia/alertState/fail_1')));
});

test('nadie borra los datos de otra cuenta', async () => {
  const db = beto();
  await assertFails(deleteDoc(doc(db, 'users/alicia/history/h1')));
  await assertFails(deleteDoc(doc(db, 'deviceStatus/alicia')));
  await assertFails(deleteDoc(doc(db, 'users/alicia/alertState/fail_1')));
});
