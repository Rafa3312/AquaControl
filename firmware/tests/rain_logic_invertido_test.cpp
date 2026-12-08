// Pruebas del sensor de lluvia con polaridad invertida (módulo de nivel de agua
// de 3 pines: ~0 en seco, sube al mojarse). Los valores salen de la prueba con
// el sensor real: seco 0-146, una gota o un rocío 1535-1835.
//
//   g++ -std=c++17 -Wall -I ../AquaControl_v3_secure rain_logic_invertido_test.cpp -o rain_inv_test
//   ./rain_inv_test
#define RAIN_WET_IS_HIGH true
#include <cstdio>
#include "rain_logic.h"

static int passed = 0;
static int failed = 0;

#define CHECK(cond, name)                                  \
  do {                                                     \
    if (cond) { passed++; }                                \
    else { failed++; std::printf("FALLA: %s\n", name); }   \
  } while (0)

static RainFilter feed(RainFilter f, uint16_t raw, int n) {
  for (int i = 0; i < n; i++) rainFilterStep(f, raw);
  return f;
}

static RainFilter fresh() { RainFilter f{}; f.valid = true; return f; }

int main() {
  const unsigned long LONG_AGO = 24UL * 60UL * 60UL * 1000UL;

  // Lecturas medidas con el sensor real
  const uint16_t SECO[]   = {0, 0, 71, 146, 0};
  const uint16_t MOJADO[] = {1535, 1584, 1712, 1835, 1619};

  for (uint16_t raw : SECO) {
    CHECK(feed(fresh(), raw, RAIN_STABLE_COUNT).valid, "INV-01 el seco (0-146) es una lectura válida");
    CHECK(!feed(fresh(), raw, RAIN_STABLE_COUNT).raining, "INV-02 el seco medido no es lluvia");
  }
  for (uint16_t raw : MOJADO) {
    CHECK(feed(fresh(), raw, RAIN_STABLE_COUNT).raining, "INV-03 una gota o un rocío medido es lluvia");
  }

  CHECK(!feed(fresh(), 1700, RAIN_STABLE_COUNT - 1).raining,
        "INV-04 tres lecturas mojadas no bastan (antirrebote)");

  // Valores límite del umbral
  CHECK(feed(fresh(), RAIN_WET_RAW, RAIN_STABLE_COUNT).raining,
        "INV-05 lectura igual al umbral cuenta como mojado");
  CHECK(!feed(fresh(), RAIN_WET_RAW - 1, RAIN_STABLE_COUNT).raining,
        "INV-06 una unidad abajo del umbral es seco");

  // Sensor que se seca: la lluvia termina tras las lecturas estables
  RainFilter wet = feed(fresh(), 1600, RAIN_STABLE_COUNT);
  CHECK(!feed(wet, 0, RAIN_STABLE_COUNT).raining, "INV-07 al secarse deja de llover");

  // Con el sensor desconectado y la resistencia a GND lee 0: seco, se riega
  RainFilter cut = feed(fresh(), 0, RAIN_STABLE_COUNT);
  CHECK(!rainEffective(cut, false, LONG_AGO), "INV-08 sensor desconectado (0) no pospone el riego");

  // Una lectura mojada se ignora mientras riega la propia zona
  RainFilter splash = feed(fresh(), 1700, RAIN_STABLE_COUNT);
  CHECK(!rainEffective(splash, true, LONG_AGO), "INV-09 el aspersor propio no cuenta como lluvia");
  CHECK(rainEffective(splash, false, LONG_AGO), "INV-10 lluvia real con el sensor mojado pospone");

  std::printf("%d pruebas OK, %d fallas\n", passed, failed);
  return failed == 0 ? 0 : 1;
}
