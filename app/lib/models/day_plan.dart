import 'schedule.dart';

/// Un riego programado de hoy, para la franja del día.
class DayRun {
  final int zone;
  final int startMinute; // minutos desde las 00:00
  final int durationMinutes;

  /// Ya pasó su hora de fin.
  final bool done;

  const DayRun(this.zone, this.startMinute, this.durationMinutes, {required this.done});

  String get timeLabel => formatMinute(startMinute);

  static String formatMinute(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
}

/// Cálculos de la franja del día y de "próximo riego" a partir de las
/// programaciones **activas**.
class DayPlan {
  static const _dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

  /// Riegos programados para el día de [now], en orden de hora.
  static List<DayRun> today(Iterable<Schedule> schedules, DateTime now) {
    final day = now.weekday - 1; // 0 = lunes, como en el modelo
    final minuteNow = now.hour * 60 + now.minute;
    final runs = [
      for (final s in schedules)
        if (s.isActive && s.days.contains(day))
          DayRun(s.zone, s.startHour * 60 + s.startMinute, s.durationMinutes,
              done: s.startHour * 60 + s.startMinute + s.durationMinutes <= minuteNow),
    ];
    runs.sort((a, b) => a.startMinute.compareTo(b.startMinute));
    return runs;
  }

  /// "Hoy 18:30, 8 min", "Mañana 06:00, 10 min", "Lun 06:00, 10 min" o null si
  /// la zona no tiene programación activa.
  static String? next(Schedule? active, DateTime now) {
    if (active == null || !active.isActive || active.days.isEmpty) return null;
    final start = active.startHour * 60 + active.startMinute;
    final minuteNow = now.hour * 60 + now.minute;
    for (var ahead = 0; ahead <= 7; ahead++) {
      final day = (now.weekday - 1 + ahead) % 7;
      if (!active.days.contains(day)) continue;
      if (ahead == 0 && start <= minuteNow) continue;
      final label = ahead == 0 ? 'Hoy' : (ahead == 1 ? 'Mañana' : _dias[day]);
      return '$label ${DayRun.formatMinute(start)}, ${active.durationLabel}';
    }
    return null;
  }

  /// Avance (0 a 1) de un riego en curso; null si no se sabe cuándo termina.
  static double? progress(DateTime? startedAt, String? stopAt, DateTime now) {
    if (startedAt == null || stopAt == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(stopAt);
    if (m == null) return null;
    var end = DateTime(startedAt.year, startedAt.month, startedAt.day,
        int.parse(m.group(1)!), int.parse(m.group(2)!));
    if (end.isBefore(startedAt)) end = end.add(const Duration(days: 1));
    final total = end.difference(startedAt).inSeconds;
    if (total <= 0) return null;
    return (now.difference(startedAt).inSeconds / total).clamp(0.0, 1.0);
  }
}
