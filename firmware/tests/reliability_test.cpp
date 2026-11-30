// Pruebas en la PC de fallas de válvula, latido y reconexión (Sprint 9).
//   g++ -std=c++17 -Wall -I ../AquaControl_v3_secure reliability_test.cpp -o reliability_test && ./reliability_test
#include <cstdio>
#include "reliability.h"

static int failures = 0;
static int total = 0;

#define CHECK(cond)                                                          \
  do {                                                                       \
    total++;                                                                 \
    if (!(cond)) { failures++; std::printf("FALLA línea %d: %s\n", __LINE__, #cond); } \
  } while (0)

static void test_la_corriente_de_arranque_no_es_falla() {
  ValveFaultState s; valveFaultReset(s);
  // Primeros 300 ms: sin corriente aún, pero no se juzga
  CHECK(valveCheck(s, 0, false, 1000) == VALVE_UNKNOWN);
  CHECK(valveCheck(s, 299, false, 1299) == VALVE_UNKNOWN);
  CHECK(!s.lowActive);
}

static void test_valvula_con_corriente_esta_bien() {
  ValveFaultState s; valveFaultReset(s);
  CHECK(valveCheck(s, 300, true, 1300) == VALVE_OK);
  CHECK(valveCheck(s, 5000, true, 6000) == VALVE_OK);
}

static void test_sin_corriente_se_confirma_tras_un_segundo() {
  ValveFaultState s; valveFaultReset(s);
  unsigned long t = 10000;
  CHECK(valveCheck(s, 300, false, t) == VALVE_UNKNOWN);          // empieza a contar
  CHECK(valveCheck(s, 800, false, t + 500) == VALVE_UNKNOWN);
  CHECK(valveCheck(s, 1299, false, t + 999) == VALVE_UNKNOWN);   // un ms antes del límite
  CHECK(valveCheck(s, 1300, false, t + 1000) == VALVE_FAULT);    // límite exacto
  CHECK(valveCheck(s, 2000, false, t + 1700) == VALVE_FAULT);
}

static void test_una_lectura_buena_reinicia_la_cuenta() {
  ValveFaultState s; valveFaultReset(s);
  unsigned long t = 10000;
  valveCheck(s, 300, false, t);
  valveCheck(s, 900, false, t + 600);
  CHECK(valveCheck(s, 1000, true, t + 700) == VALVE_OK);          // parpadeo bueno
  CHECK(valveCheck(s, 1100, false, t + 800) == VALVE_UNKNOWN);    // vuelve a contar desde cero
  CHECK(valveCheck(s, 1700, false, t + 1400) == VALVE_UNKNOWN);   // solo 600 ms de falla
  CHECK(valveCheck(s, 1900, false, t + 1800) == VALVE_FAULT);
}

static void test_reset_por_nueva_activacion() {
  ValveFaultState s; valveFaultReset(s);
  valveCheck(s, 300, false, 0);
  s.reported = true;
  valveFaultReset(s);
  CHECK(!s.reported && !s.lowActive);
}

static void test_latido_cada_30_segundos() {
  unsigned long next = 30000;
  CHECK(!heartbeatDue(29999, next));
  CHECK(heartbeatDue(30000, next));
  CHECK(heartbeatDue(45000, next));
  CHECK(HEARTBEAT_INTERVAL_MS == 30000UL);
}

static void test_latido_sobrevive_al_desborde_de_millis() {
  unsigned long next = 10;            // millis() dio la vuelta después de ~49 días
  CHECK(heartbeatDue(20, next));
  unsigned long nextBeforeWrap = 4294967290UL + 30000UL;   // programado justo antes del desborde (se desborda)
  CHECK(!heartbeatDue(4294967290UL, nextBeforeWrap));
  CHECK(heartbeatDue(100000UL, nextBeforeWrap));
}

static void test_reconexion_wifi_con_esperas_crecientes() {
  CHECK(wifiRetryDelayMs(0) == 5000UL);
  CHECK(wifiRetryDelayMs(1) == 10000UL);
  CHECK(wifiRetryDelayMs(2) == 20000UL);
  CHECK(wifiRetryDelayMs(3) == 40000UL);
  CHECK(wifiRetryDelayMs(5) == 160000UL);
  CHECK(wifiRetryDelayMs(6) == 300000UL);    // tope de 5 min (320 s se recorta)
  CHECK(wifiRetryDelayMs(255) == 300000UL);  // nunca crece sin límite
}

int main() {
  test_la_corriente_de_arranque_no_es_falla();
  test_valvula_con_corriente_esta_bien();
  test_sin_corriente_se_confirma_tras_un_segundo();
  test_una_lectura_buena_reinicia_la_cuenta();
  test_reset_por_nueva_activacion();
  test_latido_cada_30_segundos();
  test_latido_sobrevive_al_desborde_de_millis();
  test_reconexion_wifi_con_esperas_crecientes();
  std::printf("%d verificaciones, %d fallas\n", total, failures);
  return failures == 0 ? 0 : 1;
}
