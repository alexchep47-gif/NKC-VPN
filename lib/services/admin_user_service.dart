import 'nkc_api_client.dart';
import 'admin_stats_service.dart';

/// Vue serveur d’un compte; le token complet n’est jamais renvoyé par l’API.
class AdminUserRecord {
  const AdminUserRecord({
    required this.id,
    required this.token,
    required this.createdAt,
    required this.status,
    this.planName,
    this.planGb,
    this.usedGb = 0,
    this.bandwidthMbps,
    this.expiresAt,
    this.activatedByAdmin = false,
    this.quotaPolicy = 'suspend',
  });

  final int id;
  /// Empreinte tronquée renvoyée par le serveur, jamais le token brut.
  final String token;
  final DateTime createdAt;
  final String status;
  final String? planName;
  final double? planGb;
  final double usedGb;
  final double? bandwidthMbps;
  final DateTime? expiresAt;
  final bool activatedByAdmin;
  /// `suspend` : coupé quand les données sont épuisées ; `throttle` : ralenti.
  final String quotaPolicy;

  bool get revoked => status == 'revoked';
  bool get isActive => status == 'active' || status == 'throttled';
  bool get throttled => status == 'throttled';
  bool get slowsDownAfterQuota => quotaPolicy == 'throttle';

  factory AdminUserRecord.fromApi(Map<String, dynamic> json) {
    return AdminUserRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      token: json['tokenFingerprint'] as String? ?? '—',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      status: json['status'] as String? ?? 'inactive',
      planName: json['planName'] as String?,
      planGb: (json['totalGb'] as num?)?.toDouble(),
      usedGb: (json['usedGb'] as num?)?.toDouble() ?? 0,
      bandwidthMbps: (json['bandwidthMbps'] as num?)?.toDouble(),
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      activatedByAdmin: json['activatedByAdmin'] as bool? ?? false,
      quotaPolicy: json['quotaPolicy'] as String? ?? 'suspend',
    );
  }
}

class AdminUserService {
  AdminUserService._();
  static final AdminUserService instance = AdminUserService._();

  List<AdminUserRecord> _users = const [];
  List<AdminUserRecord> get users => List.unmodifiable(_users);
  int get activeCount => _users.where((user) => user.isActive).length;

  void clear() => _users = const [];

  Future<void> load() async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Connexion administrateur requise.');
    final records = <AdminUserRecord>[];
    var offset = 0;
    var total = 0;
    do {
      final response = await NkcApiClient.instance.get(
        '/admin/tokens?limit=500&offset=$offset',
        bearer: bearer,
      );
      final raw = response['items'];
      final page = raw is List
          ? raw.whereType<Map<String, dynamic>>().map(AdminUserRecord.fromApi).toList()
          : <AdminUserRecord>[];
      records.addAll(page);
      total = (response['total'] as num?)?.toInt() ?? records.length;
      if (page.isEmpty) break;
      offset += page.length;
    } while (offset < total);
    _users = records;
    _users.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  AdminUserRecord? find(String fingerprint) {
    for (final user in _users) {
      if (user.token == fingerprint) return user;
    }
    return null;
  }

  Future<bool> revokeToken(int tokenId) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) return false;
    await NkcApiClient.instance.post('/admin/tokens/$tokenId/revoke', bearer: bearer);
    await load();
    return true;
  }

  Future<bool> unrevokeToken(int tokenId) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) return false;
    await NkcApiClient.instance.post('/admin/tokens/$tokenId/unrevoke', bearer: bearer);
    await load();
    return true;
  }

  Future<bool> resetDevice(int tokenId) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) return false;
    await NkcApiClient.instance.post('/admin/tokens/$tokenId/reset-device', bearer: bearer);
    await load();
    return true;
  }

  /// Change seulement le débit maximal : forfait, consommation et échéance restent.
  Future<bool> setBandwidth(int tokenId, double bandwidthMbps) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) return false;
    await NkcApiClient.instance.put(
      '/admin/tokens/$tokenId/bandwidth',
      body: {'bandwidthMbps': bandwidthMbps},
      bearer: bearer,
    );
    await load();
    return true;
  }

  /// [policy] : `suspend` (couper) ou `throttle` (ralentir) quand les données sont épuisées.
  Future<bool> setQuotaPolicy(int tokenId, String policy) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null) return false;
    await NkcApiClient.instance.put(
      '/admin/tokens/$tokenId/quota-policy',
      body: {'quotaPolicy': policy},
      bearer: bearer,
    );
    await load();
    return true;
  }

  Future<bool> activatePlan({
    String? token,
    int? tokenId,
    required String planName,
    required double gb,
    required int days,
    required double bandwidthMbps,
  }) async {
    final bearer = AdminStatsService.instance.accessToken;
    if (bearer == null || (tokenId == null && (token == null || token.trim().isEmpty))) {
      return false;
    }
    final body = <String, dynamic>{
      'planName': planName,
      'totalGb': gb,
      'days': days,
      'bandwidthMbps': bandwidthMbps,
    };
    if (tokenId != null) {
      await NkcApiClient.instance.post('/admin/tokens/$tokenId/activate', body: body, bearer: bearer);
    } else {
      body['token'] = token!.trim();
      await NkcApiClient.instance.post('/admin/activate', body: body, bearer: bearer);
    }
    await load();
    return true;
  }

  String tokensReportCsv() {
    final buffer = StringBuffer('token_fingerprint;created_at;status;plan;quota_gb;used_gb;bandwidth_mbps;expires_at\n');
    for (final user in _users) {
      buffer.writeln('${user.token};${user.createdAt.toIso8601String()};${user.status};${user.planName ?? ''};${user.planGb ?? ''};${user.usedGb};${user.bandwidthMbps ?? ''};${user.expiresAt?.toIso8601String() ?? ''}');
    }
    return buffer.toString();
  }
}
