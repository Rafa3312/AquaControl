import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Datos de la sesión que necesita el acceso compartido.
class AccessUser {
  final String uid;
  final String? email;
  final bool emailVerified;
  final String? displayName;
  const AccessUser(this.uid, {this.email, this.emailVerified = false, this.displayName});
}

enum ShareStatus { pending, active }

/// Una invitación de acceso compartido: users/{dueño}/shares/{correo}.
class ShareInvite {
  final String ownerUid;
  final String ownerName;
  final String email;
  final ShareStatus status;
  final DateTime? invitedAt;
  const ShareInvite({
    required this.ownerUid,
    required this.ownerName,
    required this.email,
    required this.status,
    this.invitedAt,
  });

  static ShareInvite? tryParse(String ownerUid, Map<String, dynamic> data) {
    final email = data['email'];
    final status = data['status'];
    if (email is! String || email.isEmpty) return null;
    final at = data['invitedAt'];
    return ShareInvite(
      ownerUid: ownerUid,
      ownerName: data['ownerName'] is String ? data['ownerName'] as String : '',
      email: email,
      status: status == 'active' ? ShareStatus.active : ShareStatus.pending,
      invitedAt: at is Timestamp ? at.toDate() : null,
    );
  }
}

/// Acceso compartido al programador (Sprint 10, HU-17).
///
/// - **Dueño:** invita por correo (users/{uid}/shares/{correo}), ve quién tiene
///   acceso y lo revoca. Al revocar se cambia la clave local del programador
///   ([rotateKey]) para que el token que el invitado ya tenía deje de servir.
///   Si el programador no estaba en línea, la clave se cambia después con
///   [rotateKey] (límite documentado de la revocación).
/// - **Invitado:** ve sus invitaciones (por su correo verificado), las acepta y
///   controla el programador del dueño. Solo puede encender y apagar las zonas
///   y ver el estado: no cambia programaciones ni ve el historial ni los datos
///   de la cuenta del dueño (lo imponen las reglas de Firestore).
class AccessProvider extends ChangeNotifier {
  /// Máximo de personas con acceso (pendientes o activas).
  static const int maxGuests = 5;
  static final RegExp _emailRe = RegExp(r'^[^@\s/]+@[^@\s/]+\.[^@\s/]+$');

  final FirebaseFirestore _firestore;

  /// Cambia la clave local del programador (DeviceProvider.rotateToken).
  final Future<bool> Function()? _rotateKey;

  /// Se llama al aceptar o dejar un acceso: recibe el uid del dueño o null.
  final Future<void> Function(String? ownerUid)? _onControlChanged;

  /// Mandan el correo de verificación y refrescan el usuario (token incluido,
  /// porque las reglas leen email_verified del token).
  final Future<void> Function()? _sendVerification;
  final Future<void> Function()? _refreshUser;

  AccessUser? _user;
  List<ShareInvite> _guests = [];
  List<ShareInvite> _invitations = [];
  String? _controlOwnerUid;
  String? _controlOwnerName;
  bool _needsRotation = false;

  StreamSubscription<AccessUser?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _guestsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _invitesSub;

  AccessProvider({
    FirebaseFirestore? firestore,
    Stream<AccessUser?>? userChanges,
    Future<bool> Function()? rotateKey,
    Future<void> Function(String? ownerUid)? onControlChanged,
    Future<void> Function()? sendVerification,
    Future<void> Function()? refreshUser,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _rotateKey = rotateKey,
        _onControlChanged = onControlChanged,
        _sendVerification = sendVerification ?? _defaultSendVerification,
        _refreshUser = refreshUser ?? _defaultRefreshUser {
    _authSub = (userChanges ??
            FirebaseAuth.instance.userChanges().map((u) => u == null
                ? null
                : AccessUser(u.uid,
                    email: u.email, emailVerified: u.emailVerified, displayName: u.displayName)))
        .listen(_onUser);
  }

  static Future<void> _defaultSendVerification() async =>
      FirebaseAuth.instance.currentUser?.sendEmailVerification();

  static Future<void> _defaultRefreshUser() async {
    final user = FirebaseAuth.instance.currentUser;
    await user?.reload();
    await user?.getIdToken(true); // las reglas leen email_verified del token
  }

  /// Manda el correo de verificación. Devuelve true si se envió.
  Future<bool> sendVerificationEmail() async {
    try {
      await _sendVerification?.call();
      return true;
    } catch (e) {
      debugPrint('[Compartir] No se pudo enviar la verificación: $e');
      return false;
    }
  }

  /// Vuelve a leer si el correo ya se verificó.
  Future<void> refreshVerification() async {
    try {
      await _refreshUser?.call();
    } catch (e) {
      debugPrint('[Compartir] No se pudo refrescar el usuario: $e');
    }
  }

  /// Personas que invité (dueño).
  List<ShareInvite> get guests => List.unmodifiable(_guests);

  /// Invitaciones que recibí y aún no acepté (invitado).
  List<ShareInvite> get invitations => List.unmodifiable(_invitations.where((i) => i.status == ShareStatus.pending));

  /// Dueño cuyo programador controlo, o null si controlo el mío.
  String? get controlOwnerUid => _controlOwnerUid;
  String get controlOwnerName => _controlOwnerName ?? '';
  bool get isGuest => _controlOwnerUid != null;

  /// El dueño revocó a alguien y la clave local aún no se pudo cambiar.
  bool get needsRotation => _needsRotation;

  bool get emailVerified => _user?.emailVerified ?? false;
  bool get signedIn => _user != null;

  String _guestKey(String uid) => 'guest_owner_$uid';

  Future<void> _onUser(AccessUser? user) async {
    final changed = _user?.uid != user?.uid;
    _user = user;
    await _guestsSub?.cancel();
    await _invitesSub?.cancel();
    if (changed) {
      _guests = [];
      _invitations = [];
      _controlOwnerUid = null;
      _controlOwnerName = null;
    }
    notifyListeners();
    if (user == null) return;

    if (changed) await _restoreControl(user.uid);

    _guestsSub = _firestore.collection('users/${user.uid}/shares').snapshots().listen(
      (snap) {
        _guests = [
          for (final d in snap.docs)
            if (ShareInvite.tryParse(user.uid, d.data()) case final i?) i,
        ];
        notifyListeners();
      },
      onError: (e) => debugPrint('[Compartir] Error al leer los accesos: $e'),
    );

    final email = user.email?.toLowerCase();
    if (email != null && user.emailVerified) {
      _invitesSub = _firestore.collectionGroup('shares').where('email', isEqualTo: email).snapshots().listen(
        (snap) {
          _invitations = [
            for (final d in snap.docs)
              if (d.reference.parent.parent?.id case final owner?)
                if (ShareInvite.tryParse(owner, d.data()) case final i?) i,
          ];
          notifyListeners();
        },
        onError: (e) => debugPrint('[Compartir] Error al leer las invitaciones: $e'),
      );
    }
  }

  Future<void> _restoreControl(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final owner = prefs.getString(_guestKey(uid));
    if (owner == null) return;
    _controlOwnerUid = owner;
    _controlOwnerName = prefs.getString('${_guestKey(uid)}_name') ?? '';
    await _onControlChanged?.call(owner);
  }

  /// Valida un correo; devuelve un mensaje de error o null.
  static String? validateEmail(String email) =>
      _emailRe.hasMatch(email.trim()) ? null : 'invalid';

  /// Invita a [email] a controlar mi programador. Devuelve null si salió bien
  /// o un código de error: invalid, self, limit, duplicate, session, failed.
  Future<String?> invite(String email) async {
    final user = _user;
    if (user == null) return 'session';
    final clean = email.trim().toLowerCase();
    if (validateEmail(clean) != null) return 'invalid';
    if (clean == user.email?.toLowerCase()) return 'self';
    if (_guests.any((g) => g.email == clean)) return 'duplicate';
    if (_guests.length >= maxGuests) return 'limit';
    try {
      await _firestore.doc('users/${user.uid}/shares/$clean').set({
        'email': clean,
        'status': 'pending',
        'role': 'control',
        'ownerName': user.displayName ?? user.email ?? '',
        'invitedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      debugPrint('[Compartir] No se pudo invitar: $e');
      return 'failed';
    }
  }

  /// Revoca el acceso de [email] y cambia la clave local del programador.
  /// Devuelve null si todo salió bien, 'rotate' si el acceso se quitó pero la
  /// clave no se pudo cambiar (programador sin conexión) o 'failed'.
  Future<String?> revoke(String email) async {
    final user = _user;
    if (user == null) return 'session';
    try {
      await _firestore.doc('users/${user.uid}/shares/${email.toLowerCase()}').delete();
    } catch (e) {
      debugPrint('[Compartir] No se pudo revocar: $e');
      return 'failed';
    }
    final rotated = await rotateKey();
    return rotated ? null : 'rotate';
  }

  /// Cambia la clave local del programador. Se puede repetir desde la pantalla
  /// si la revocación ocurrió sin conexión con el programador.
  Future<bool> rotateKey() async {
    final ok = await (_rotateKey?.call() ?? Future.value(false));
    _needsRotation = !ok;
    notifyListeners();
    return ok;
  }

  /// Acepta una invitación y pasa a controlar el programador del dueño.
  /// Devuelve null o un código: verify, session, failed.
  Future<String?> accept(ShareInvite invite) async {
    final user = _user;
    if (user == null) return 'session';
    if (!user.emailVerified) return 'verify';
    try {
      await _firestore.doc('users/${invite.ownerUid}/shares/${invite.email}').update({
        'status': 'active',
        'acceptedAt': FieldValue.serverTimestamp(),
        'guestUid': user.uid,
      });
    } catch (e) {
      debugPrint('[Compartir] No se pudo aceptar: $e');
      return 'failed';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_guestKey(user.uid), invite.ownerUid);
    await prefs.setString('${_guestKey(user.uid)}_name', invite.ownerName);
    _controlOwnerUid = invite.ownerUid;
    _controlOwnerName = invite.ownerName;
    notifyListeners();
    await _onControlChanged?.call(invite.ownerUid);
    return null;
  }

  /// El invitado deja de usar el programador compartido (borra su acceso).
  Future<void> leave() async {
    final user = _user;
    final owner = _controlOwnerUid;
    if (user == null || owner == null) return;
    try {
      await _firestore.doc('users/$owner/shares/${user.email?.toLowerCase()}').delete();
    } catch (e) {
      debugPrint('[Compartir] No se pudo salir del acceso: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_guestKey(user.uid));
    await prefs.remove('${_guestKey(user.uid)}_name');
    _controlOwnerUid = null;
    _controlOwnerName = null;
    notifyListeners();
    await _onControlChanged?.call(null);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _guestsSub?.cancel();
    _invitesSub?.cancel();
    super.dispose();
  }
}
