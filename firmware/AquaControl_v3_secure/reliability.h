/**
 * ============================================================
 *  Confiabilidad: fallas de válvula, latido y reconexión  (Sprint 9)
 *  Sin dependencias de Arduino: se prueba en la PC (firmware/tests).
 * ============================================================
 *
 *  Catálogo de fallas (HU-12) y su severidad:
 *    - Válvula atascada o desconectada : CRÍTICA  (se apaga la zona por seguridad)
 *    - Sensor de humedad o lluvia en falla : ADVERTENCIA (se riega según la programación)
 *    - Sin conexión : CRÍTICA, la detecta el servidor (el programador no
 *      puede avisar que está desconectado) a partir de los latidos.
 *
 *  Modo sin conexión (HU-13): el reloj RTC conserva la hora y los horarios se
 *  ejecutan sin Internet ni app; los registros se guardan y se sincronizan al
 *  reconectar. Esta lógica cubre el latido de 30 s y la reconexión Wi-Fi.
 * ============================================================
 */
#pragma once
#include <stdint.h>

// ─── Válvula atascada o desconectada ─────────────────────────────────────────
#define FAULT_INRUSH_MS    300     // la corriente de arranque del relé no cuenta
#define FAULT_CONFIRM_MS   1000    // sin corriente por este tiempo = falla

enum ValveVerdict : uint8_t { VALVE_UNKNOWN, VALVE_OK, VALVE_FAULT };

struct ValveFaultState {
  bool          lowActive;     // la lectura de corriente está en bajo
  unsigned long lowSinceMs;    // desde cuándo
  bool          reported;      // ya se reportó esta activación
};

inline void valveFaultReset(ValveFaultState& s) {
  s.lowActive = false; s.lowSinceMs = 0; s.reported = false;
}

// msOn: ms desde que se activó el relé. senseOn: hay corriente en la bobina.
// Los primeros FAULT_INRUSH_MS se ignoran (el arranque disparaba falsas
// alarmas de válvula atascada). Después, la falta de corriente debe durar
// FAULT_CONFIRM_MS seguidos para confirmarse; una lectura buena la reinicia.
inline ValveVerdict valveCheck(ValveFaultState& s, unsigned long msOn, bool senseOn, unsigned long nowMs) {
  if (msOn < FAULT_INRUSH_MS) { s.lowActive = false; return VALVE_UNKNOWN; }
  if (senseOn) { s.lowActive = false; return VALVE_OK; }
  if (!s.lowActive) { s.lowActive = true; s.lowSinceMs = nowMs; return VALVE_UNKNOWN; }
  if (nowMs - s.lowSinceMs >= FAULT_CONFIRM_MS) return VALVE_FAULT;
  return VALVE_UNKNOWN;
}

// ─── Latido al servidor ──────────────────────────────────────────────────────
#define HEARTBEAT_INTERVAL_MS   30000UL   // un latido cada 30 s
#define HEARTBEAT_RETRY_MS      30000UL   // tras un fallo, el siguiente es igual de pronto

inline bool heartbeatDue(unsigned long nowMs, unsigned long nextMs) {
  return (long)(nowMs - nextMs) >= 0;
}

// ─── Reconexión Wi-Fi ────────────────────────────────────────────────────────
// Si el router se reinicia, el ESP32 reintenta con esperas crecientes
// (5 s, 10 s, 20 s… hasta 5 min) en lugar de intentar una sola vez.
#define WIFI_RETRY_BASE_MS   5000UL
#define WIFI_RETRY_MAX_MS    300000UL

inline unsigned long wifiRetryDelayMs(uint8_t attempt) {
  unsigned long d = WIFI_RETRY_BASE_MS;
  for (uint8_t i = 0; i < attempt && d < WIFI_RETRY_MAX_MS; i++) d *= 2;
  return d > WIFI_RETRY_MAX_MS ? WIFI_RETRY_MAX_MS : d;
}
