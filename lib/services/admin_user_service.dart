import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import 'notification_service.dart';
import 'nkc_api_client.dart';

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
    required String adminApiKey,
    double? bandwidthMbps,
  }) async {
    final normalizedToken = token.trim().toUpperCase();
    if (normalizedToken.length < 4 ||
        adminApiKey.trim().isEmpty ||
        days < 1 ||
        days > 365 ||
        gb < 0) {
      return false;
    }

    await load();
    final existing = find(normalizedToken);
    if (existing?.revoked == true) return false;

    final effectiveBandwidthMbps = bandwidthMbps ?? 10;
    final response = await NkcApiClient.instance.activatePlan(
      adminApiKey: adminApiKey,
      token: normalizedToken,
      planName: planName,
      quotaGb: gb,
      days: days,
      bandwidthMbps: effectiveBandwidthMbps,
    );
    if (response == null) return false;

    final isUnlimited = gb == 0 ||
        planName.toUpperCase().contains('ILLIMIT') ||
        planName.toUpperCase().contains('UNLIMIT');
    final storedGb = isUnlimited ? 9999.0 : gb;
    final now = DateTime.now();
    final expiresAt = DateTime.tryParse(response['expires_at'] as String? ?? '')
            ?.toLocal() ??
        now.add(Duration(days: days));
    final activatedAt = response['activated_at'] as String?;
    var user = existing;
    if (user == null) {
      user = AdminUserRecord(token: normalizedToken, createdAt: now);
      _users.add(user);
    }
    user
      ..planName = planName
      ..planGb = storedGb
      ..planDays = days
      ..bandwidthMbps = effectiveBandwidthMbps
      ..expiresAt = expiresAt
      ..revoked = false
      ..activatedByAdmin = true;
    await _persist();

    final prefs = await SharedPreferences.getInstance();
    final localToken = prefs.getString('nkc_token')?.trim().toUpperCase();
    if (localToken == normalizedToken) {
      await prefs.setBool('nkc_has_plan', true);
      await prefs.setDouble('nkc_remaining_gb', storedGb);
      await prefs.setDouble('nkc_used_gb', 0);
      await prefs.setDouble('nkc_total_gb', storedGb);
      final label =
          '${expiresAt.day.toString().padLeft(2, '0')}/${expiresAt.month.toString().padLeft(2, '0')}/${expiresAt.year}';
      await prefs.setString('nkc_expires_at', label);
      await prefs.setString('nkc_plan_name', planName);
      await prefs.setBool('nkc_token_revoked', false);
      await prefs.setDouble('nkc_bandwidth_mbps', effectiveBandwidthMbps);

      final history = prefs.getStringList('nkc_recharge_history') ?? [];
      final gbPart = isUnlimited ? 'Unlimited' : '${gb.toStringAsFixed(0)} GB';
      final bwPart = 'BW ${effectiveBandwidthMbps.toStringAsFixed(0)} Mbps';
      history.insert(0, 'ADMIN · $planName · $gbPart · $days d · $bwPart · $label');
      await prefs.setStringList('nkc_recharge_history', history);

      if (activatedAt != null && activatedAt.isNotEmpty) {
        await prefs.setString(
          'nkc_last_activation_notified_$normalizedToken',
          activatedAt,
        );
      }
      await NkcNotifications.instance.showPlanActivated(
        planName: planName,
        gbLabel: S.formatGb(storedGb, unlimited: isUnlimited),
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
