'use strict';

// Alertas de fallas y modo sin conexión (Sprint 9, HU-12 y HU-13).
//
// - Catálogo de fallas con su severidad (acción de mejora del Sprint 8).
// - Límite de una alerta por tipo de falla cada 30 minutos (el Wi-Fi que
//   fluctúa generaba decenas de avisos de "sin conexión").
// - Detección de "sin conexión" desde el servidor: el programador no puede
//   avisar que está desconectado, así que manda un latido cada 30 s y una
//   función programada revisa cada 5 min quién dejó de mandarlo.

/** Severidades: critical = atender ya · warning = revisar · info = informativo. */
const LEVELS = ['critical', 'warning', 'info'];

/**
 * Catálogo de fallas. "zone" indica si la falla es de una zona (válvula,
 * sensor de humedad) o del sistema (sensor de lluvia, conexión).
 */
const FAULT_CATALOG = {
  fail:       { level: 'critical', scope: 'zone',   name: 'Válvula atascada o desconectada' },
  sensor:     { level: 'warning',  scope: 'zone',   name: 'Sensor de humedad sin lectura' },
  rainsensor: { level: 'warning',  scope: 'system', name: 'Sensor de lluvia sin lectura' },
  offline:    { level: 'critical', scope: 'system', name: 'Programador sin conexión' },
};

/** Tipos de aviso que son fallas y están sujetos al límite de frecuencia. */
const FAULT_TYPES = Object.keys(FAULT_CATALOG);

/** Una alerta por tipo de falla (y zona) cada 30 minutos. */
const ALERT_WINDOW_MS = 30 * 60 * 1000;

/** El programador manda un latido cada 30 s. */
const HEARTBEAT_INTERVAL_S = 30;
/** Sin latidos por este tiempo se considera sin conexión (5 latidos perdidos + margen). */
const OFFLINE_AFTER_MS = 10 * 60 * 1000;

/** Severidad de un tipo de aviso ('info' para los avisos normales de riego). */
function alertLevel(type) {
  return FAULT_CATALOG[type]?.level ?? 'info';
}

/** Clave del límite de frecuencia: la misma falla en la misma zona. */
function alertKey(type, zone) {
  return `${type}_${zone ?? 0}`;
}

/**
 * ¿Se debe enviar esta alerta? Las que no son fallas siempre pasan; una falla
 * solo si pasaron 30 min desde la última del mismo tipo y zona.
 */
function shouldAlert(type, lastAlertMs, nowMs) {
  if (!FAULT_TYPES.includes(type)) return true;
  if (typeof lastAlertMs !== 'number') return true;
  return nowMs - lastAlertMs >= ALERT_WINDOW_MS;
}

/** Valida el latido que manda el ESP32 cada 30 s. */
function validateHeartbeat(body) {
  if (body === null || typeof body !== 'object') return { ok: false, error: 'Cuerpo inválido' };
  const { uid, device, rssi, uptime, firmware } = body;
  if (typeof uid !== 'string' || uid.length === 0 || uid.length > 128 || uid.includes('/')) {
    return { ok: false, error: 'uid inválido' };
  }
  if (device !== undefined && (typeof device !== 'string' || device.length > 16)) {
    return { ok: false, error: 'device inválido' };
  }
  if (rssi !== undefined && (!Number.isInteger(rssi) || rssi < -120 || rssi > 0)) {
    return { ok: false, error: 'rssi inválido' };
  }
  if (uptime !== undefined && (!Number.isInteger(uptime) || uptime < 0 || uptime > 3.2e9)) {
    return { ok: false, error: 'uptime inválido' };
  }
  if (firmware !== undefined && (typeof firmware !== 'string' || firmware.length > 12)) {
    return { ok: false, error: 'firmware inválido' };
  }
  return {
    ok: true,
    heartbeat: {
      uid,
      device: device ?? null,
      rssi: rssi ?? null,
      uptime: uptime ?? null,
      firmware: firmware ?? null,
    },
  };
}

/**
 * Qué hacer con el estado de un programador al revisar sus latidos.
 * `status` es el documento deviceStatus/{uid}: { lastSeenMs, offline }.
 * Devuelve 'offline' (hay que alertar), 'ok' (sigue en línea) o 'already'
 * (ya estaba marcado sin conexión y ya se alertó).
 */
function offlineDecision(status, nowMs) {
  if (!status || typeof status.lastSeenMs !== 'number') return 'ok';
  if (nowMs - status.lastSeenMs < OFFLINE_AFTER_MS) return 'ok';
  return status.offline === true ? 'already' : 'offline';
}

/** Un latido después de estar sin conexión significa que volvió. */
function isReconnect(status) {
  return !!status && status.offline === true;
}

module.exports = {
  ALERT_WINDOW_MS,
  FAULT_CATALOG,
  FAULT_TYPES,
  HEARTBEAT_INTERVAL_S,
  LEVELS,
  OFFLINE_AFTER_MS,
  alertKey,
  alertLevel,
  isReconnect,
  offlineDecision,
  shouldAlert,
  validateHeartbeat,
};
