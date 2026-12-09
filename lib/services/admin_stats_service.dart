import 'nkc_api_client.dart';

class AdminStats {
  const AdminStats({
    required this.activeUsers,
    required this.tokens,
    required this.gbConsumedToday,
    required this.gbConsumedWeek,
    required this.quotaSyncSeconds,
  });

  final int activeUsers;
  final Map<String, int> tokens;
  final double gbConsumedToday;
  final double gbConsumedWeek;
  final int quotaSyncSeconds;
  int get totalUsers => tokens.values.fold(0, (sum, value) => sum + value);
  int get revokedUsers => tokens['revoked'] ?? 0;

  factory AdminStats.fromApi(Map<String, dynamic> json) {
    final rawTokens = json['tokens'];
    final counts = <String, int>{};
    if (rawTokens is Map) {
      for (final entry in rawTokens.entries) {
        if (entry.value is num) counts[entry.key.toString()] = (entry.value as num).toInt();
      }
    }
    return AdminStats(
      activeUsers: (json['activeUsers'] as num?)?.toInt() ?? 0,
      tokens: counts,
      gbConsumedToday: (json['gbConsumedDay'] as num?)?.toDouble() ?? 0,
      gbConsumedWeek: (json['gbConsumedWeek'] as num?)?.toDouble() ?? 0,
      quotaSyncSeconds: (json['quotaSyncSeconds'] as num?)?.toInt() ?? 60,
    );
  }
}

class AdminStatsService {
  AdminStatsService._();
  static final AdminStatsService instance = AdminStatsService._();

  String? _accessToken;
  String? get accessToken => _accessToken;

  Future<bool> login({required String username, required String password}) async {
    _accessToken = null;
    final response = await NkcApiClient.instance.post(
      '/admin/login',
      body: {'username': username.trim(), 'password': password},
    );
    final token = response['accessToken'];
    if (token is! String || token.isEmpty) return false;
    _accessToken = token;
    return true;
  }

  void logout() => _accessToken = null;

  Future<AdminStats> loadStats() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Connexion administrateur requise.');
    final response = await NkcApiClient.instance.get('/admin/stats', bearer: bearer);
    return AdminStats.fromApi(response);
  }

  Future<int> loadQuotaSyncSeconds() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Connexion administrateur requise.');
    final response = await NkcApiClient.instance.get('/admin/settings', bearer: bearer);
    return (response['quotaSyncSeconds'] as num?)?.toInt() ?? 60;
  }

  Future<int> updateQuotaSyncSeconds(int seconds) async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Connexion administrateur requise.');
    final response = await NkcApiClient.instance.put(
      '/admin/settings',
      body: {'quotaSyncSeconds': seconds},
      bearer: bearer,
    );
    return (response['quotaSyncSeconds'] as num?)?.toInt() ?? seconds;
  }
}
