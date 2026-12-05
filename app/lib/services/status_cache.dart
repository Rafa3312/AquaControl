import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Último estado del programador que respondió (GET /status) y a qué hora.
class CachedStatus {
  final Map<String, dynamic> status;
  final DateTime at;
  const CachedStatus(this.status, this.at);
}

/// Caché local del último estado (Sprint 9, HU-13): sin conexión la app sigue
/// mostrando lo último que supo (humedad, lluvia, última decisión del riego
/// inteligente) y desde cuándo, en lugar de pantallas vacías.
class StatusCache {
  static const _key = 'last_status_v1';

  Future<void> save(Map<String, dynamic> status, DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode({'at': at.toIso8601String(), 'status': status}));
  }

  /// null si no hay nada guardado o está dañado.
  Future<CachedStatus?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.tryParse('${map['at']}');
      final status = map['status'];
      if (at == null || status is! Map) return null;
      return CachedStatus(Map<String, dynamic>.from(status), at);
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
