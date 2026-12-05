'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  ALERT_WINDOW_MS,
  FAULT_CATALOG,
  OFFLINE_AFTER_MS,
  alertKey,
  alertLevel,
  isReconnect,
  offlineDecision,
  shouldAlert,
  validateHeartbeat,
} = require('../lib/alerts');
const { buildMessage } = require('../lib/notifications');

const MIN = 60 * 1000;

test('cada falla del catálogo tiene severidad, ámbito y nombre', () => {
  assert.deepEqual(Object.keys(FAULT_CATALOG).sort(), ['fail', 'offline', 'rainsensor', 'sensor']);
  assert.equal(alertLevel('fail'), 'critical');
  assert.equal(alertLevel('offline'), 'critical');
  assert.equal(alertLevel('sensor'), 'warning');
  assert.equal(alertLevel('rainsensor'), 'warning');
});

test('los avisos normales del riego son informativos', () => {
  for (const type of ['start', 'end', 'skip', 'reduce', 'postpone', 'cancel', 'online']) {
    assert.equal(alertLevel(type), 'info', type);
  }
});

test('la clave del límite distingue tipo y zona', () => {
  assert.equal(alertKey('fail', 1), 'fail_1');
  assert.equal(alertKey('fail', 2), 'fail_2');
  assert.equal(alertKey('offline', 0), 'offline_0');
  assert.equal(alertKey('rainsensor', undefined), 'rainsensor_0');
});

test('una falla se alerta una vez cada 30 min (valores límite)', () => {
  const t0 = 1_000_000_000;
  assert.equal(shouldAlert('fail', undefined, t0), true);                          // primera vez
  assert.equal(shouldAlert('fail', t0, t0 + 1), false);
  assert.equal(shouldAlert('fail', t0, t0 + ALERT_WINDOW_MS - 1), false);          // 29 min 59 s
  assert.equal(shouldAlert('fail', t0, t0 + ALERT_WINDOW_MS), true);               // 30 min exactos
  assert.equal(ALERT_WINDOW_MS, 30 * MIN);
});

test('los avisos que no son fallas nunca se limitan', () => {
  assert.equal(shouldAlert('start', 1000, 1001), true);
  assert.equal(shouldAlert('end', 1000, 1001), true);
});

test('el latido válido se acepta y los campos fuera de rango se rechazan', () => {
  const ok = validateHeartbeat({ uid: 'u1', device: 'A1B2C3', rssi: -61, uptime: 3600, firmware: '3.7' });
  assert.equal(ok.ok, true);
  assert.equal(ok.heartbeat.rssi, -61);
  assert.equal(validateHeartbeat({ uid: 'u1' }).ok, true);
  assert.equal(validateHeartbeat(null).ok, false);
  assert.equal(validateHeartbeat({ uid: 'a/b' }).error, 'uid inválido');
  assert.equal(validateHeartbeat({ uid: 'u1', rssi: 5 }).error, 'rssi inválido');
  assert.equal(validateHeartbeat({ uid: 'u1', rssi: -121 }).error, 'rssi inválido');
  assert.equal(validateHeartbeat({ uid: 'u1', uptime: -1 }).error, 'uptime inválido');
  assert.equal(validateHeartbeat({ uid: 'u1', device: 'x'.repeat(17) }).error, 'device inválido');
  assert.equal(validateHeartbeat({ uid: 'u1', firmware: 'x'.repeat(13) }).error, 'firmware inválido');
});

test('sin conexión: a los 10 min exactos se alerta, antes no (valores límite)', () => {
  const now = 10_000_000_000;
  assert.equal(offlineDecision({ lastSeenMs: now - OFFLINE_AFTER_MS + 1 }, now), 'ok');
  assert.equal(offlineDecision({ lastSeenMs: now - OFFLINE_AFTER_MS }, now), 'offline');
  assert.equal(offlineDecision({ lastSeenMs: now - 60 * MIN }, now), 'offline');
});

test('ya marcado sin conexión no se vuelve a alertar; sin datos no hay alerta', () => {
  const now = 10_000_000_000;
  assert.equal(offlineDecision({ lastSeenMs: now - 60 * MIN, offline: true }, now), 'already');
  assert.equal(offlineDecision(undefined, now), 'ok');
  assert.equal(offlineDecision({}, now), 'ok');
});

test('un latido tras estar sin conexión es una reconexión', () => {
  assert.equal(isReconnect({ offline: true }), true);
  assert.equal(isReconnect({ offline: false }), false);
  assert.equal(isReconnect(undefined), false);
});

test('los mensajes de sin conexión y reconexión explican qué pasa', () => {
  const off = buildMessage({ type: 'offline', zone: 0 }, 'Programador');
  assert.equal(off.title, 'Programador sin conexión');
  assert.match(off.body, /siguen ejecutándose/);
  assert.equal(off.severity, 'error');
  const on = buildMessage({ type: 'online', zone: 0 }, 'Programador');
  assert.equal(on.title, 'Programador reconectado');
  assert.equal(on.severity, 'info');
});
