import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import 'notification_service.dart';

/// Utilisateur connu côté admin (registre local réel).
class AdminUserRecord {
  AdminUserRecord({
    required this.token,
    required this.createdAt,
    this.planName,
    this.planGb,
    this.planDays,
    this.bandwidthMbps,
    this.expiresAt,
    this.revoked = false,
    this.activatedByAdmin = false,
  });

  final String token;
  final DateTime createdAt;
  String? planName;
  double? planGb;
  int? planDays;
  /// Always set by admin (1–100 Mb/s). No "unlimited" bandwidth option.
  double? bandwidthMbps;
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
        'bandwidthMbps': bandwidthMbps,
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
      bandwidthMbps: (j['bandwidthMbps'] as num?)?.toDouble(),
      expiresAt: j['expiresAt'] != null
          ? DateTime.tryParse(j['expiresAt'] as String)
          : null,
      revoked: j['revoked'] as bool? ?? false,
      activatedByAdmin: j['activatedByAdmin'] as bool? ?? false,
    );
  }
}

class AdminUserService {
  AdminUserService._();
  static final AdminUserService instance = AdminUserService._();

  static const _key = 'nkc_admin_user_registry';

  List<AdminUserRecord> _users = [];

  List<AdminUserRecord> get users {
    final copy = List<AdminUserRecord>.from(_users);
    copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List.unmodifiable(copy);
  }

  int get activeCount => users.where((u) => u.isActive).length;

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

  Future<void> ensureRegistered(String token) async {
    if (token.isEmpty) return;
    await load();
    final i = _users.indexWhere((u) => u.token == token);
    if (i >= 0) return;
    _users.add(AdminUserRecord(token: token, createdAt: DateTime.now()));
    await _persist();
  }

  AdminUserRecord? find(String token) {
    for (final u in _users) {
      if (u.token == token) return u;
    }
    return null;
  }

  Future<bool> revokeToken(String token) async {
    await load();
    final u = find(token);
    if (u == null) return false;
    u.revoked = true;
    u.planName = null;
    u.planGb = null;
    u.planDays = null;
    u.bandwidthMbps = null;
    u.expiresAt = null;
    await _persist();

    final p = await SharedPreferences.getInstance();
    final local = p.getString('nkc_token');
    if (local == token) {
      await p.setBool('nkc_has_plan', false);
      await p.setDouble('nkc_remaining_gb', 0);
      await p.setDouble('nkc_used_gb', 0);
      await p.setDouble('nkc_total_gb', 0);
      await p.remove('nkc_expires_at');
      await p.remove('nkc_bandwidth_mbps');
      await p.setBool('nkc_token_revoked', true);
    }
    return true;
  }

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

  Future<bool> activatePlan({
    required String token,
    required String planName,
    required double gb,
    required int days,
    double? bandwidthMbps,
  }) async {
    await load();
    var u = find(token);
    if (u == null) {
      u = AdminUserRecord(token: token, createdAt: DateTime.now());
      _users.add(u);
    }
    if (u.revoked) return false;

    final isUnlimited = planName.toUpperCase().contains('ILLIMIT') ||
        planName.toUpperCase().contains('UNLIMIT') ||
        gb <= 0 ||
        gb >= 500;
    // Store a high internal quota for unlimited so local remaining logic works;
    // UI displays "Illimité" / "Unlimited" when plan name or value indicates it.
    final storedGb = isUnlimited ? 9999.0 : gb;

    final exp = DateTime.now().add(Duration(days: days));
    u.planName = planName;
    u.planGb = storedGb;
    u.planDays = days;
    u.bandwidthMbps = bandwidthMbps;
    u.expiresAt = exp;
    u.activatedByAdmin = true;
    await _persist();

    final p = await SharedPreferences.getInstance();
    final local = p.getString('nkc_token');
    if (local == token) {
      await p.setBool('nkc_has_plan', true);
      await p.setDouble('nkc_remaining_gb', storedGb);
      await p.setDouble('nkc_used_gb', 0);
      await p.setDouble('nkc_total_gb', storedGb);
      final label =
          '${exp.day.toString().padLeft(2, '0')}/${exp.month.toString().padLeft(2, '0')}/${exp.year}';
      await p.setString('nkc_expires_at', label);
      await p.setString('nkc_plan_name', planName);
      await p.setBool('nkc_token_revoked', false);
      if (bandwidthMbps != null) {
        await p.setDouble('nkc_bandwidth_mbps', bandwidthMbps);
      } else {
        await p.remove('nkc_bandwidth_mbps');
      }

      final hist = p.getStringList('nkc_recharge_history') ?? [];
      final gbPart = isUnlimited ? 'Unlimited' : '${gb.toStringAsFixed(0)} GB';
      final bwPart = bandwidthMbps == null
          ? 'BW n/a'
          : 'BW ${bandwidthMbps.toStringAsFixed(0)} Mbps';
      hist.insert(0, 'ADMIN · $planName · $gbPart · $days d · $bwPart · $label');
      await p.setStringList('nkc_recharge_history', hist);

      await p.setBool('nkc_plan_just_activated', true);
      await NkcNotifications.instance.showPlanActivated(
        planName: planName,
        gbLabel: S.formatGb(
          storedGb,
          unlimited: isUnlimited,
        ),
      );
    }
    return true;
  }

  String tokensReportCsv() {
    final buf = StringBuffer();
    buf.writeln(
      'token;created_at;revoked;plan;gb;days;bandwidth_mbps;expires_at;activated_by_admin;active',
    );
    for (final u in users) {
      buf.writeln(
        '${u.token};'
        '${u.createdAt.toIso8601String()};'
        '${u.revoked};'
        '${u.planName ?? ''};'
        '${u.planGb ?? ''};'
        '${u.planDays ?? ''};'
        '${u.bandwidthMbps ?? ''};'
        '${u.expiresAt?.toIso8601String() ?? ''};'
        '${u.activatedByAdmin};'
        '${u.isActive}',
      );
    }
    return buf.toString();
  }
}
