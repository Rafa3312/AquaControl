/**
 * ============================================================
 *  Cuándo dispara una programación  (corrección del Sprint 8→9)
 *  Sin dependencias de Arduino: se prueba en la PC (firmware/tests).
 * ============================================================
 *
 *  Antes la ventana era de ±1 minuto: una programación de las 3:45 se
 *  disparaba desde las 3:44 (un minuto antes) y se comparaban solo minutos,
 *  así que dependía de en qué segundo se hacía la comparación.
 *
 *  Ahora una programación dispara en su minuto exacto, nunca antes:
 *    hora de inicio <= hora actual < hora de inicio + SCHEDULE_GRACE_SEC
 *  La gracia absorbe un bucle ocupado (envío de avisos, reconexión) sin
 *  disparar más tarde de lo razonable. Cada programación dispara una vez
 *  por día (lo controla lastFired* de la zona).
 * ============================================================
 */
#pragma once
#include <stdint.h>

#define SCHEDULE_GRACE_SEC   60

// Segundos desde la medianoche.
inline int32_t secOfDay(int hour, int minute, int second) {
  return (int32_t)hour * 3600 + (int32_t)minute * 60 + second;
}

// true si la programación de las startHour:startMinute ya toca disparar.
inline bool scheduleDue(int nowSec, int startHour, int startMinute) {
  int32_t delta = nowSec - secOfDay(startHour, startMinute, 0);
  return delta >= 0 && delta < SCHEDULE_GRACE_SEC;
}

// Segundos que faltan para la próxima vez (hoy) que toca una programación;
// -1 si ya pasó hoy. Sirve para el diagnóstico en el Monitor Serial.
inline int32_t secondsUntil(int nowSec, int startHour, int startMinute) {
  int32_t delta = secOfDay(startHour, startMinute, 0) - nowSec;
  return delta >= 0 ? delta : -1;
}

// Duración de un riego manual: acepta segundos (pruebas de 10 s) o minutos.
// seconds > 0 manda; con 0 se usan los minutos; ambos 0 = sin apagado automático.
inline uint32_t manualDurationSec(uint32_t minutes, uint32_t seconds) {
  if (seconds > 0) return seconds;
  return minutes * 60UL;
}
