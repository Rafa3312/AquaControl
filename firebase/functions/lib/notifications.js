'use strict';

const crypto = require('node:crypto');

// skip, reduce y sensor: riego inteligente por humedad (Sprint 6, HU-10)
// postpone, cancel y rainsensor: riego por lluvia (Sprint 7, HU-11)
const EVENT_TYPES = [
  'start', 'end', 'fail', 'skip', 'reduce', 'sensor',
  'postpone', 'cancel', 'rainsensor',
];
/** rainsensor es del sensor general de lluvia: se envía con zona 0. */
const GENERAL_TYPES = ['rainsensor'];
const SOURCES = ['manual', 'schedule'];
const MAX_ZONES = 2;

/** Nombre por defecto de una zona cuando el usuario no la ha renombrado. */
function defaultZoneName(zone) {
  return `Zona ${zone}`;
}

/** Extrae el token de un encabezado "Authorization: Bearer <token>". */
function bearerToken(header) {
  if (typeof header !== 'string' || !header.startsWith('Bearer ')) return null;
  const token = header.slice(7).trim();
  return token.length > 0 ? token : null;
}

/** Compara dos tokens en tiempo constante para no filtrar información por tiempos. */
function tokensEqual(received, stored) {
  if (typeof received !== 'string' || typeof stored !== 'string') return false;
  const a = Buffer.from(received);
  const b = Buffer.from(stored);
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

/**
 * Valida el cuerpo que envía el ESP32. No se confía en el dispositivo:
 * cualquier campo fuera de rango rechaza la petición.
 */
function validateEvent(body) {
  if (body === null || typeof body !== 'object') return { ok: false, error: 'Cuerpo inválido' };
  const { uid, type, zone, source = 'schedule', minutes, device, moisture, threshold } = body;

  if (typeof uid !== 'string' || uid.length === 0 || uid.length > 128 || uid.includes('/')) {
    return { ok: false, error: 'uid inválido' };
  }
  if (!EVENT_TYPES.includes(type)) return { ok: false, error: 'type inválido' };
  const minZone = GENERAL_TYPES.includes(type) ? 0 : 1;
  if (!Number.isInteger(zone) || zone < minZone || zone > MAX_ZONES) {
    return { ok: false, error: 'zone inválida' };
  }
  if (!SOURCES.includes(source)) return { ok: false, error: 'source inválido' };
  if (minutes !== undefined && (!Number.isInteger(minutes) || minutes < 0 || minutes > 1440)) {
    return { ok: false, error: 'minutes inválido' };
  }
  if (device !== undefined && (typeof device !== 'string' || device.length > 16)) {
    return { ok: false, error: 'device inválido' };
  }
  if (moisture !== undefined && (!Number.isInteger(moisture) || moisture < 0 || moisture > 100)) {
    return { ok: false, error: 'moisture inválido' };
  }
  if (threshold !== undefined && (!Number.isInteger(threshold) || threshold < 10 || threshold > 90)) {
    return { ok: false, error: 'threshold inválido' };
  }

  return {
    ok: true,
    event: {
      uid,
      type,
      zone,
      source,
      minutes: minutes ?? null,
      device: device ?? null,
      moisture: moisture ?? null,
      threshold: threshold ?? null,
    },
  };
}

/** Arma el título y el texto de la notificación que verá el usuario. */
function buildMessage(event, zoneName) {
  const name = zoneName || defaultZoneName(event.zone);
  const manual = event.source === 'manual';

  switch (event.type) {
    case 'start': {
      const base = manual ? 'Encendiste el riego manualmente.' : 'Comenzó el riego programado.';
      const extra = event.minutes ? ` Durará ${event.minutes} min.` : '';
      return { title: `Riego iniciado · ${name}`, body: base + extra, severity: 'info' };
    }
    case 'end': {
      const body = event.minutes ? `La zona regó ${event.minutes} min.` : 'El riego terminó.';
      return { title: `Riego terminado · ${name}`, body, severity: 'info' };
    }
    case 'skip':
      return {
        title: `Riego omitido · ${name}`,
        body: `Humedad ${event.moisture}% (umbral ${event.threshold}%): omitido por humedad suficiente.`,
        severity: 'info',
      };
    case 'reduce': {
      const extra = event.minutes ? ` (${event.minutes} min)` : '';
      return {
        title: `Riego reducido · ${name}`,
        body: `Humedad ${event.moisture}% (umbral ${event.threshold}%): se regó la mitad${extra}.`,
        severity: 'info',
      };
    }
    case 'postpone': {
      const extra = event.minutes ? ` Durará ${event.minutes} min cuando llegue el momento.` : '';
      return {
        title: `Riego pospuesto por lluvia · ${name}`,
        body: `Está lloviendo y el riego se reintenta cada 15 min, hasta 2 h.${extra}`,
        severity: 'info',
      };
    }
    case 'cancel':
      return {
        title: `Riego cancelado por lluvia · ${name}`,
        body: 'Siguió lloviendo 2 h y el riego programado se canceló.',
        severity: 'info',
      };
    case 'rainsensor':
      return {
        title: 'Sensor de lluvia sin lectura',
        body: 'Los riegos se ejecutan según la programación y la humedad. Revisa el sensor de lluvia.',
        severity: 'error',
      };
    // offline y online los genera el servidor (latidos del programador, Sprint 9)
    case 'offline':
      return {
        title: 'Programador sin conexión',
        body: 'Dejó de reportarse hace más de 10 min. Los riegos programados siguen ejecutándose con su reloj interno. Revisa el Wi-Fi y la alimentación.',
        severity: 'error',
      };
    case 'online':
      return {
        title: 'Programador reconectado',
        body: 'Volvió la conexión. Se sincronizan los registros guardados mientras estuvo sin Internet.',
        severity: 'info',
      };
    case 'sensor':
      return {
        title: `Sensor de humedad sin lectura · ${name}`,
        body: 'Se regó según lo programado. Revisa la conexión del sensor.',
        severity: 'error',
      };
    case 'fail':
    default:
      return {
        title: `Falla en ${name}`,
        body: 'La válvula no respondió y la zona se apagó por seguridad. Revisa la conexión.',
        severity: 'error',
      };
  }
}

/** Códigos de FCM que indican que un token ya no sirve y debe borrarse. */
const STALE_TOKEN_CODES = [
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
];

module.exports = {
  EVENT_TYPES,
  MAX_ZONES,
  STALE_TOKEN_CODES,
  bearerToken,
  buildMessage,
  defaultZoneName,
  tokensEqual,
  validateEvent,
};
