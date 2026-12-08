/// "hace 5 min", "hace 2 h", "hace 3 días": cuánto lleva algo sin cambiar.
String timeAgo(DateTime? since, DateTime now) {
  if (since == null) return 'nunca';
  final d = now.difference(since);
  if (d.inSeconds < 60) return 'hace un momento';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  final days = d.inDays;
  return 'hace $days ${days == 1 ? 'día' : 'días'}';
}
