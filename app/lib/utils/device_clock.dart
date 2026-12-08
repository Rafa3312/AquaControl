/// Reloj del programador (ESP32 + RTC) frente al del teléfono.
///
/// Si el reloj del ESP32 va atrasado o adelantado, los riegos programados
/// ocurren a una hora distinta de la que ve el usuario (p. ej. se programa a
/// las 3:45 con el teléfono marcando 3:43 y el riego no llega). La app compara
/// ambas horas y corrige el reloj del programador cuando difieren.
class DeviceClock {
  /// Diferencia máxima tolerada antes de corregir el reloj del programador.
  /// Con 20 s, un riego programado a las 4:18 podía empezar a las 4:18:11 en el
  /// reloj del teléfono; con 5 s llega al minuto que se eligió.
  static const int maxDriftSeconds = 5;

  /// Lee el campo "rtc" de GET /status ("AAAA-MM-DDTHH:MM:SS", hora local).
  /// Devuelve null si falta o no es una fecha válida.
  static DateTime? parse(Object? rtc) {
    if (rtc is! String) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})$').firstMatch(rtc);
    if (m == null) return null;
    final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    if (v[1] < 1 || v[1] > 12 || v[2] < 1 || v[2] > 31 || v[3] > 23 || v[4] > 59 || v[5] > 59) {
      return null;
    }
    return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
  }

  /// Segundos de diferencia (positivo = el programador va adelantado).
  static int driftSeconds(DateTime device, DateTime phone) =>
      device.difference(phone).inSeconds;

  /// true si hay que corregir el reloj del programador.
  static bool needsSync(Object? rtc, DateTime phone) {
    final device = parse(rtc);
    if (device == null) return false;
    return driftSeconds(device, phone).abs() > maxDriftSeconds;
  }

  /// Hora local del teléfono en el formato que entiende POST /sync-time.
  static String format(DateTime local) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}'
        'T${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}
