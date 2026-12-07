import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Utilisateur connu côté admin (registre local tant que le serveur n'est pas branché).
class AdminUserRecord {
  AdminUserRecord({
    required this.token,
    required this.createdAt,
    this.planName,
    this.planGb,
    this.planDays,
    this.expiresAt,
    this.revoked = false,
    this.activatedByAdmin = false,
  });

  final String token;
  final DateTime createdAt;
  String? planName;
  double? planGb;
  int? planDays;
  DateTime? expiresAt;
  bool revoked;
  bool activatedByAdmin;

  bool get isActive {
    if (revoked) return false;
    if (expiresAt == null) return false;
    return expiresAt!.isAfter(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'createdAt': createdAt.toIso8601String(),
        'planName': planName,
        'planGb': planGb,
        'planDays': planDays,
        'expiresAt': expiresAt?.toIso8601String(),
        'revoked': revoked,
        'activatedByAdmin': activatedByAdmin,
      };

  factory AdminUserRecord.fromJson(Map<String, dynamic> j) {
    return AdminUserRecord(
      token: j['token'] as String? ?? '',
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ??
          DateTime.now(),
      planName: j['planName'] as String?,
      planGb: (j['planGb'] as num?)?.toDouble(),
      planDays: (j['planDays'] as num?)?.toInt(),
      expiresAt: j['expiresAt'] != null
          ? DateTime.tryParse(j['expiresAt'] as String)
          : null,
      revoked: j['revoked'] as bool? ?? false,
      activatedByAdmin: j['activatedByAdmin'] as bool? ?? false,
    );
  }
}

/// Registre admin local (tokens, activation, révocation).
/// Quand le serveur sera branché, ces opérations passeront par l'API.
class AdminUserService {
  AdminUserService._();
  static final AdminUserService instance = AdminUserService._();

  static const _key = 'nkc_admin_user_registry';

  List<AdminUserRecord> _users = [];

  List<AdminUserRecord> get users =>
      List.unmodifiable(_users..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null || raw.isEmpty) {
      _users = [];
      return;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _users = list
          .map((e) => AdminUserRecord.fromJson(e as Map<String, dynamic>))
          .where((u) => u.token.isNotEmpty)
          .toList();
    } catch (_) {
      _users = [];
    }
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_users.map((u) => u.toJson()).toList());
    await p.setString(_key, encoded);
  }

  /// Enregistre / met à jour le token de l'appareil courant.
  Future<void> ensureRegistered(String token) async {
    if (token.isEmpty) return;
    await load();
    final i = _users.indexWhere((u) => u.token == token);
    if (i >= 0) return;
    _users.add(AdminUserRecord(token: token, createdAt: DateTime.now()));
    await _persist();
  }

  AdminUserRecord? find(String token) {
    try {
      return _users.firstWhere((u) => u.token == token);
    } catch (_) {
      return null;
    }
  }

  /// Révocation admin : le token ne peut plus activer de session.
  Future<bool> revokeToken(String token) async {
    await load();
    final u = find(token);
    if (u == null) return false;
    u.revoked = true;
    u.planName = null;
    u.planGb = null;
    u.planDays = null;
    u.expiresAt = null;
    await _persist();

    // Si c'est le token local, on coupe le forfait sur l'appareil.
    final p = await SharedPreferences.getInstance();
    final local = p.getString('nkc_token');
    if (local == token) {
      await p.setBool('nkc_has_plan', false);
      await p.setDouble('nkc_remaining_gb', 0);
      await p.setDouble('nkc_used_gb', 0);
      await p.setDouble('nkc_total_gb', 0);
      await p.remove('nkc_expires_at');
      await p.setBool('nkc_token_revoked', true);
    }
    return true;
  }

  /// Réactive un token révoqué (sans forfait).
  Future<bool> unrevokeToken(String token) async {
    await load();
    final u = find(token);
    if (u == null) return false;
    u.revoked = false;
    await _persist();
    final p = await SharedPreferences.getInstance();
    final local = p.getString('nkc_token');
    if (local == token) {
      await p.setBool('nkc_token_revoked', false);
    }
    return true;
  }

  /// Activation forfait par admin (sans paiement).
  Future<bool> activatePlan({
    required String token,
    required String planName,
    required double gb,
    required int days,
  }) async {
    await load();
    var u = find(token);
    if (u == null) {
      u = AdminUserRecord(token: token, createdAt: DateTime.now());
      _users.add(u);
    }
    if (u.revoked) return false;

    final exp = DateTime.now().add(Duration(days: days));
    u.planName = planName;
    u.planGb = gb;
    u.planDays = days;
    u.expiresAt = exp;
    u.activatedByAdmin = true;
    await _persist();

    // Applique sur l'appareil si c'est le token local.
    final p = await SharedPreferences.getInstance();
    final local = p.getString('nkc_token');
    if (local == token) {
      await p.setBool('nkc_has_plan', true);
      await p.setDouble('nkc_remaining_gb', gb);
      await p.setDouble('nkc_used_gb', 0);
      await p.setDouble('nkc_total_gb', gb);
      final label =
          '${exp.day.toString().padLeft(2, '0')}/${exp.month.toString().padLeft(2, '0')}/${exp.year}';
      await p.setString('nkc_expires_at', label);
      await p.setBool('nkc_token_revoked', false);

      final hist = p.getStringList('nkc_recharge_history') ?? [];
      hist.insert(0, 'ADMIN · $planName · $gb Go · $days j · $label');
      await p.setStringList('nkc_recharge_history', hist);
    }
    return true;
  }

  /// Export CSV de tous les tokens.
  String tokensReportCsv() {
    final buf = StringBuffer();
    buf.writeln(
      'token;created_at;revoked;plan;gb;days;expires_at;activated_by_admin;active',
    );
    for (final u in users) {
      buf.writeln(
        '${u.token};'
        '${u.createdAt.toIso8601String()};'
        '${u.revoked};'
        '${u.planName ?? ''};'
        '${u.planGb ?? ''};'
        '${u.planDays ?? ''};'
        '${u.expiresAt?.toIso8601String() ?? ''};'
        '${u.activatedByAdmin};'
        '${u.isActive}',
      );
    }
    return buf.toString();
  }
}
