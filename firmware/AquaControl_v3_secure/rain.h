/**
 * ============================================================
 *  Sensor de lluvia  (Sprint 7, SB7-01)
 * ============================================================
 *
 *  Conexión: módulo con salida analógica
 *    + -> 3V3 (nunca 5 V)   - -> GND   S (AO) -> GPIO36 (rotulado VP o SVP)
 *    Resistencia de 10 kΩ de S a GND: si el sensor se desconecta, la
 *    entrada queda en 0 y cuenta como seco (el riego sigue la programación).
 *
 *  Polaridad (RAIN_WET_IS_HIGH en rain_logic.h):
 *    - Módulo de nivel de agua de 3 pines: seco ~0, mojado ~1500-1850.
 *      Umbral RAIN_WET_RAW = 800 (medido con el sensor real).
 *    - Módulo YL-83: seco ~3800-4000, mojado ~1000-1500 (polaridad inversa).
 *
 *  Instalación: el sensor va FUERA del alcance del aspersor (ver
 *  docs/sprints/sprint-07.md). Así no se moja con el propio riego.
 * ============================================================
 */
#pragma once
#include <Arduino.h>
#include "rain_logic.h"

#define RAIN_PIN 36

// Promedio de 4 lecturas del ADC para quitar ruido.
inline uint16_t rainRead() {
  uint32_t sum = 0;
  for (uint8_t i = 0; i < 4; i++) {
    sum += analogRead(RAIN_PIN);
    delay(2);
  }
  return (uint16_t)(sum / 4);
}
