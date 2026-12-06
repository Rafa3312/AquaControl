import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Resumen de lo que se guarda de una cuenta ("Mis datos", Sprint 10, HU-15).
/// Un dato que no se pudo consultar vale [unknown].
class AccountSummary {
  static const unknown = -1;

  final int zones;
  final int notifications;
  final int historyRecords;
  final int dailySummaries;
  final int backups;
  final int sharedAccess;
  const AccountSummary({
    this.zones = 0,
    this.notifications = 0,
    this.historyRecords = 0,
    this.dailySummaries = 0,
    this.backups = 0,
    this.sharedAccess = 0,
  });
}

/// Consultar, corregir y eliminar los datos de la cuenta.
class AccountService {
  /// Subcolecciones de users/{uid} que se consultan y se borran.
  static const collections = [
    'zones',
    'notifications',
    'history',
    'dailyStats',
    'backups',
    'shares',
    'fcmTokens',
    'alertState',
  ];

  final FirebaseFirestore _firestore;

  /// Cambia el nombre en Firebase Auth.
  final Future<void> Function(String name)? _updateName;

  /// Elimina el usuario de Firebase Auth. Debe lanzar una excepción cuyo
  /// mensaje contenga "requires-recent-login" si hace falta volver a iniciar sesión.
  final Future<void> Function()? _deleteAuthUser;

  AccountService({
    FirebaseFirestore? firestore,
    Future<void> Function(String name)? updateName,
    Future<void> Function()? deleteAuthUser,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _updateName = updateName,
        _deleteAuthUser = deleteAuthUser;

  /// Cuántos documentos hay en [path]. Si no se puede consultar (sin conexión o
  /// sin permiso) devuelve [AccountSummary.unknown] en vez de dejar la pantalla
  /// esperando para siempre.
  Future<int> _count(String path) async {
    try {
      final snap = await _firestore.collection(path).get().timeout(const Duration(seconds: 8));
      return snap.size;
    } catch (e) {
      debugPrint('[Mis datos] No se pudo contar $path: $e');
      return AccountSummary.unknown;
    }
  }

  /// Cuántos datos de cada tipo guarda la cuenta.
  Future<AccountSummary> summary(String uid) async => AccountSummary(
        zones: await _count('users/$uid/zones'),
        notifications: await _count('users/$uid/notifications'),
        historyRecords: await _count('users/$uid/history'),
        dailySummaries: await _count('users/$uid/dailyStats'),
        backups: await _count('users/$uid/backups'),
        sharedAccess: await _count('users/$uid/shares'),
      );

  /// Valida un nombre; devuelve un mensaje de error o null.
  static String? validateName(String name) {
    final value = name.trim();
    if (value.isEmpty) return 'Escribe tu nombre';
    if (value.length > 60) return 'Máximo 60 caracteres';
    return null;
  }

  /// Corrige el nombre de la cuenta. Devuelve un mensaje de error o null.
  Future<String?> updateName(String name) async {
    final error = validateName(name);
    if (error != null) return error;
    try {
      await _updateName?.call(name.trim());
      return null;
    } catch (_) {
      return 'No se pudo guardar el nombre. Revisa tu conexión.';
    }
  }

  /// Elimina todos los datos de la cuenta y, al final, la cuenta de Firebase
  /// Auth: subcolecciones, el perfil y la vinculación del programador.
  /// Devuelve null, 'reauth' (hay que volver a iniciar sesión) o 'failed'.
  Future<String?> deleteAll(String uid) async {
    try {
      for (final name in collections) {
        await _deleteCollection('users/$uid/$name');
      }
      await _firestore.doc('users/$uid').delete();
      await _firestore.doc('devices/$uid').delete();
      await _firestore.doc('deviceStatus/$uid').delete();
    } catch (_) {
      return 'failed';
    }
    try {
      await _deleteAuthUser?.call();
      return null;
    } catch (e) {
      return '$e'.contains('requires-recent-login') ? 'reauth' : 'failed';
    }
  }

  Future<void> _deleteCollection(String path) async {
    while (true) {
      final snap = await _firestore.collection(path).limit(400).get();
      if (snap.docs.isEmpty) return;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }
}
