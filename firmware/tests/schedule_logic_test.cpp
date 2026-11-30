// Pruebas en la PC de cuándo dispara una programación.
//   g++ -std=c++17 -Wall -I ../AquaControl_v3_secure schedule_logic_test.cpp -o schedule_logic_test && ./schedule_logic_test
#include <cstdio>
#include "schedule_logic.h"

static int failures = 0;
static int total = 0;

#define CHECK(cond)                                                          \
  do {                                                                       \
    total++;                                                                 \
    if (!(cond)) { failures++; std::printf("FALLA línea %d: %s\n", __LINE__, #cond); } \
  } while (0)

static void test_no_dispara_antes_de_la_hora() {
  // Programación de las 3:45: a las 3:43 y a las 3:44:59 todavía no
  CHECK(!scheduleDue(secOfDay(3, 43, 0), 3, 45));
  CHECK(!scheduleDue(secOfDay(3, 44, 0), 3, 45));
  CHECK(!scheduleDue(secOfDay(3, 44, 59), 3, 45));
}

static void test_dispara_en_su_minuto() {
  CHECK(scheduleDue(secOfDay(3, 45, 0), 3, 45));    // límite inferior incluido
  CHECK(scheduleDue(secOfDay(3, 45, 30), 3, 45));
  CHECK(scheduleDue(secOfDay(3, 45, 59), 3, 45));   // último segundo de la ventana
}

static void test_no_dispara_despues_de_la_gracia() {
  CHECK(!scheduleDue(secOfDay(3, 46, 0), 3, 45));   // 60 s después: ya no
  CHECK(!scheduleDue(secOfDay(4, 45, 0), 3, 45));
}

static void test_limites_del_dia() {
  CHECK(scheduleDue(secOfDay(0, 0, 0), 0, 0));       // medianoche
  CHECK(scheduleDue(secOfDay(23, 59, 59), 23, 59));  // último segundo del día
  CHECK(!scheduleDue(secOfDay(23, 58, 59), 23, 59));
  CHECK(!scheduleDue(secOfDay(0, 0, 0), 23, 59));    // el día siguiente no cuenta
}

static void test_segundos_hasta_la_proxima() {
  CHECK(secondsUntil(secOfDay(3, 43, 0), 3, 45) == 120);   // faltan 2 minutos
  CHECK(secondsUntil(secOfDay(3, 45, 0), 3, 45) == 0);
  CHECK(secondsUntil(secOfDay(3, 45, 1), 3, 45) == -1);    // ya pasó hoy
}

static void test_duracion_manual_en_segundos_o_minutos() {
  CHECK(manualDurationSec(0, 10) == 10);      // prueba de 10 s
  CHECK(manualDurationSec(1, 10) == 10);      // los segundos mandan sobre los minutos
  CHECK(manualDurationSec(5, 0) == 300);      // 5 min
  CHECK(manualDurationSec(0, 0) == 0);        // sin apagado automático
  CHECK(manualDurationSec(120, 0) == 7200);
}

int main() {
  test_no_dispara_antes_de_la_hora();
  test_dispara_en_su_minuto();
  test_no_dispara_despues_de_la_gracia();
  test_limites_del_dia();
  test_segundos_hasta_la_proxima();
  test_duracion_manual_en_segundos_o_minutos();
  std::printf("%d verificaciones, %d fallas\n", total, failures);
  return failures == 0 ? 0 : 1;
}
