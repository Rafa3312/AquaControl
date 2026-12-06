// Sustituto mínimo de Arduino.h para correr pruebas en la PC.
#pragma once
#include <cstdint>

extern int g_analog_calls;
inline int analogRead(uint8_t) { g_analog_calls++; return 2000; }
inline void analogReadResolution(int) {}
inline void delay(unsigned long) {}
