import 'dart:math' as math;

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

  /// PIN / code admin : les 6 derniers chiffres des numeros admin, ou code fixe.
  static bool isAdminCode(String input) {
    final cleaned = input.replaceAll(RegExp(r'\D'), '');
    const admin1 = '698877771';
    const admin2 = '679682272';
    const pin = 'NKCADMIN';
    final upper = input.trim().toUpperCase().replaceAll(' ', '');
    if (upper == pin || upper == 'NKC-ADMIN') return true;
    if (cleaned.length >= 6) {
      final tail = cleaned.length >= 9 ? cleaned.substring(cleaned.length - 9) : cleaned;
      if (tail == admin1 || tail == admin2) return true;
      if (cleaned.endsWith('877771') || cleaned.endsWith('682272')) return true;
    }
    return false;
  }
}
