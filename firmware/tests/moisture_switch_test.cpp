// Pruebas del interruptor del sensor de humedad (MOISTURE_SENSOR_ENABLED).
// Sin Arduino: se compila y corre en la PC.
//
//   g++ -std=c++17 -Wall -I stubs -I ../AquaControl_v3_secure moisture_switch_test.cpp -o moisture_switch_test
//   ./moisture_switch_test
#include <cstdio>
#include "Arduino.h"

int g_analog_calls = 0;

#ifdef SIN_SENSOR
#define MOISTURE_SENSOR_ENABLED false
#endif
#include "moisture.h"

static int passed = 0;
static int failed = 0;

#define CHECK(cond, name)                                  \
  do {                                                     \
    if (cond) { passed++; }                                \
    else { failed++; std::printf("FALLA: %s\n", name); }   \
  } while (0)

int main() {
  MoistureReading r = moistureRead(32);
#ifdef SIN_SENSOR
  CHECK(!r.valid, "sin sensor la lectura es invalida");
  CHECK(r.percent == 0, "sin sensor no hay porcentaje");
  CHECK(g_analog_calls == 0, "sin sensor no se lee la entrada flotante");
#else
  CHECK(r.valid, "con sensor la lectura valida pasa");
  CHECK(r.raw == 2000, "con sensor se promedia la lectura");
  CHECK(r.percent == moisturePercent(2000), "con sensor se calcula el porcentaje");
  CHECK(g_analog_calls == MOISTURE_SAMPLES, "con sensor se toman todas las muestras");
#endif
  std::printf("%d correctas, %d fallas\n", passed, failed);
  return failed ? 1 : 0;
}
