'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const logger = require('firebase-functions/logger');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const {
  bearerToken,
  defaultZoneName,
  tokensEqual,
  validateEvent,
} = require('./lib/notifications');
const { validateBatch } = require('./lib/history');
const { saveRecords } = require('./lib/history_store');
const { validateHeartbeat } = require('./lib/alerts');
const { checkOffline, deliver, recordHeartbeat } = require('./lib/deliver');

initializeApp();
const db = getFirestore();
const deps = () => ({ db, FieldValue, getMessaging, nowMs: Date.now() });

/** Autentica al ESP32: mismo token Bearer de la vinculación (devices/{uid}.token). */
async function authorizeDevice(req, res) {
  const token = bearerToken(req.get('Authorization'));
  if (!token) {
    res.status(401).json({ ok: false, error: 'Token requerido' });
    return false;
  }
  return { token };
}

async function deviceAllowed(uid, token) {
  const device = await db.doc(`devices/${uid}`).get();
  return device.exists && tokensEqual(token, device.get('token'));
}

/**
 * Recibe los avisos de inicio, fin y falla del riego que envía el ESP32,
 * los guarda en users/{uid}/notifications y, si el usuario dio su
 * consentimiento, envía la notificación push con Firebase Cloud Messaging.
 * Las fallas se limitan a una alerta por tipo y zona cada 30 min (Sprint 9).
 */
exports.deviceEvent = onRequest({ region: 'us-central1', maxInstances: 5 }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'Método no permitido' });
    return;
  }
  const auth = await authorizeDevice(req, res);
  if (!auth) return;

  const parsed = validateEvent(req.body);
  if (!parsed.ok) {
    res.status(400).json({ ok: false, error: parsed.error });
    return;
  }
  const event = parsed.event;

  try {
    if (!(await deviceAllowed(event.uid, auth.token))) {
      // No se registra el token: solo el uid para poder investigar
      logger.warn('Aviso rechazado: dispositivo no autorizado', { uid: event.uid });
      res.status(401).json({ ok: false, error: 'Dispositivo no autorizado' });
      return;
    }

    // zona 0 = sensor general de lluvia: no tiene nombre de zona
    const zone = event.zone === 0 ? null : await db.doc(`users/${event.uid}/zones/${event.zone}`).get();
    const zoneName = event.zone === 0
      ? 'Sensor de lluvia'
      : zone.get('name') || defaultZoneName(event.zone);

    const result = await deliver(deps(), event, zoneName);
    logger.info('Aviso procesado', { uid: event.uid, type: event.type, zone: event.zone, ...result });
    res.json({ ok: true, sent: result.sent, suppressed: result.suppressed });
  } catch (err) {
    logger.error('Error al procesar el aviso', { uid: event.uid, error: err.message });
    res.status(500).json({ ok: false, error: 'Error interno' });
  }
});

/**
 * Recibe el historial de riegos que guarda el ESP32 en su memoria (Sprint 8,
 * HU-14) y lo escribe en users/{uid}/history y en el resumen diario
 * users/{uid}/dailyStats (HU-16). Es idempotente: un reenvío tras una
 * desconexión no duplica registros ni consumo.
 */
exports.deviceHistory = onRequest({ region: 'us-central1', maxInstances: 5 }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'Método no permitido' });
    return;
  }
  const auth = await authorizeDevice(req, res);
  if (!auth) return;

  const parsed = validateBatch(req.body);
  if (!parsed.ok) {
    res.status(400).json({ ok: false, error: parsed.error });
    return;
  }
  const { uid, device, records } = parsed.batch;

  try {
    if (!(await deviceAllowed(uid, auth.token))) {
      logger.warn('Historial rechazado: dispositivo no autorizado', { uid });
      res.status(401).json({ ok: false, error: 'Dispositivo no autorizado' });
      return;
    }

    const { saved, duplicates } = await saveRecords(db, FieldValue, uid, device, records);
    logger.info('Historial procesado', { uid, saved, duplicates });
    res.json({ ok: true, saved, duplicates });
  } catch (err) {
    logger.error('Error al procesar el historial', { uid, error: err.message });
    res.status(500).json({ ok: false, error: 'Error interno' });
  }
});

/**
 * Latido del programador (Sprint 9, HU-13): el ESP32 lo manda cada 30 s. Si
 * estaba marcado sin conexión, avisa que se reconectó.
 */
exports.deviceHeartbeat = onRequest({ region: 'us-central1', maxInstances: 5 }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'Método no permitido' });
    return;
  }
  const auth = await authorizeDevice(req, res);
  if (!auth) return;

  const parsed = validateHeartbeat(req.body);
  if (!parsed.ok) {
    res.status(400).json({ ok: false, error: parsed.error });
    return;
  }
  const { heartbeat } = parsed;

  try {
    if (!(await deviceAllowed(heartbeat.uid, auth.token))) {
      res.status(401).json({ ok: false, error: 'Dispositivo no autorizado' });
      return;
    }
    const { reconnected } = await recordHeartbeat(deps(), heartbeat);
    res.json({ ok: true, reconnected });
  } catch (err) {
    logger.error('Error al procesar el latido', { uid: heartbeat.uid, error: err.message });
    res.status(500).json({ ok: false, error: 'Error interno' });
  }
});

/**
 * Cada 5 minutos revisa los latidos: el programador no puede avisar que está
 * sin conexión, así que lo detecta el servidor (Sprint 9, HU-12).
 */
exports.checkOffline = onSchedule({ region: 'us-central1', schedule: 'every 5 minutes' }, async () => {
  const marked = await checkOffline(deps());
  logger.info('Revisión de conexión', { marked });
});
