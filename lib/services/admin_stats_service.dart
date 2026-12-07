import 'dart:math' as math;

import '../config/generated_config.dart';

/// Statistiques admin (demo locale tant que le serveur n'est pas branche).
/// Acces reserve aux deux administrateurs NKC.
class AdminStats {
  const AdminStats({
    required this.activeUsers,
    required this.totalUsersToday,
    required this.totalUsersWeek,
    required this.gbConsumedToday,
    required this.gbConsumedWeek,
    required this.peakHour,
    required this.peakHourUsers,
    required this.hourlyActive,
    required this.dailyActive,
    required this.topPlans,
  });

  final int activeUsers;
  final int totalUsersToday;
  final int totalUsersWeek;
  final double gbConsumedToday;
  final double gbConsumedWeek;
  final int peakHour; // 0-23
  final int peakHourUsers;
  final List<int> hourlyActive; // 24 values
  final List<int> dailyActive; // 7 values (lun-dim)
  final List<MapEntry<String, int>> topPlans;

  String get peakHourLabel {
    final h = peakHour.toString().padLeft(2, '0');
    return '$h:00 - ${(peakHour + 1) % 24}:00'.padLeft(2, '0');
  }
}

class AdminStatsService {
  /// Codes secrets des 2 administrateurs uniquement.
  static final String adminCode1 =
      generatedConfigValues['NKC_ADMIN_TOKEN_1'] ?? '';
  static final String adminCode2 =
      generatedConfigValues['NKC_ADMIN_TOKEN_2'] ?? '';

  /// Genere un jeu de stats realiste (sinusoidales jour/semaine) pour la demo.
  /// Remplacer par un appel API serveur des que disponible.
  AdminStats snapshot() {
    final now = DateTime.now();
    final rnd = math.Random(now.day * 100 + now.hour);

    final hourly = List<int>.generate(24, (h) {
      // Affluence type: creux nuit, pic 12h et 19h-21h
      final base = 8 +
          18 * math.sin((h - 6) / 24 * 2 * math.pi).clamp(0, 1) +
          22 * math.exp(-math.pow(h - 13, 2) / 18) +
          28 * math.exp(-math.pow(h - 20, 2) / 12);
      return (base + rnd.nextInt(6)).round().clamp(2, 80);
    });

    final daily = List<int>.generate(7, (d) {
      final w = 40 + 25 * math.sin((d - 1) / 7 * 2 * math.pi) + rnd.nextInt(12);
      return w.round().clamp(20, 120);
    });

    var peakH = 0;
    var peakU = 0;
    for (var i = 0; i < 24; i++) {
      if (hourly[i] > peakU) {
        peakU = hourly[i];
        peakH = i;
      }
    }

    final activeNow = hourly[now.hour];
    final todayTotal = hourly.reduce((a, b) => a + b);
    final weekTotal = daily.reduce((a, b) => a + b);

    return AdminStats(
      activeUsers: activeNow,
      totalUsersToday: (todayTotal * 0.55).round(),
      totalUsersWeek: (weekTotal * 0.7).round(),
      gbConsumedToday: todayTotal * 0.35 + rnd.nextDouble() * 8,
      gbConsumedWeek: weekTotal * 0.42 + rnd.nextDouble() * 40,
      peakHour: peakH,
      peakHourUsers: peakU,
      hourlyActive: hourly,
      dailyActive: daily,
      topPlans: const [
        MapEntry('BEST SELLER 5 Go', 42),
        MapEntry('15 Go', 28),
        MapEntry('30 Go', 19),
        MapEntry('50 Go', 11),
      ],
    );
  }

  /// Vérifie un token administrateur fourni par la configuration protégée.
  static bool isAdminCode(String input) {
    final normalized = input
        .trim()
        .toUpperCase()
        .replaceAll(' ', '')
        .replaceAll('É', 'E')
        .replaceAll('é', 'E');
    final configuredCodes = [adminCode1, adminCode2]
        .map((code) => code.trim().toUpperCase())
        .where((code) => code.isNotEmpty && !code.startsWith('['));
    return configuredCodes.contains(normalized);
  }
}
