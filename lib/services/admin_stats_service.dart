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
    required this.generatedAt,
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
  final DateTime generatedAt;

  String get peakHourLabel {
    final h = peakHour.toString().padLeft(2, '0');
    final next = ((peakHour + 1) % 24).toString().padLeft(2, '0');
    return '$h:00 - $next:00';
  }

  /// Rapport texte / CSV téléchargeable.
  String toReportText({required String period}) {
    final buf = StringBuffer();
    buf.writeln('NKC VPN — Rapport administrateur');
    buf.writeln('Période: $period');
    buf.writeln('Généré le: ${generatedAt.toIso8601String()}');
    buf.writeln('');
    buf.writeln('=== RÉSUMÉ ===');
    buf.writeln('Utilisateurs actifs;$activeUsers');
    buf.writeln('Connexions estimées (jour);$totalUsersToday');
    buf.writeln('Connexions estimées (semaine);$totalUsersWeek');
    buf.writeln('Pic horaire;$peakHourLabel');
    buf.writeln('Utilisateurs au pic;$peakHourUsers');
    buf.writeln('Go consommés (jour);${gbConsumedToday.toStringAsFixed(2)}');
    buf.writeln('Go consommés (semaine);${gbConsumedWeek.toStringAsFixed(2)}');
    buf.writeln('');
    buf.writeln('=== AFFLUENCE HORAIRE (0-23) ===');
    buf.writeln('Heure;Actifs');
    for (var i = 0; i < hourlyActive.length; i++) {
      buf.writeln('${i.toString().padLeft(2, '0')}h;${hourlyActive[i]}');
    }
    buf.writeln('');
    buf.writeln('=== AFFLUENCE JOURNALIÈRE (Lun→Dim) ===');
    const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    buf.writeln('Jour;Actifs');
    for (var i = 0; i < dailyActive.length; i++) {
      final label = i < days.length ? days[i] : 'J$i';
      buf.writeln('$label;${dailyActive[i]}');
    }
    buf.writeln('');
    buf.writeln('=== FORFAITS LES PLUS CHOISIS ===');
    buf.writeln('Forfait;Nombre');
    for (final e in topPlans) {
      buf.writeln('${e.key};${e.value}');
    }
    buf.writeln('');
    buf.writeln('© NKC VPN — Rapport confidentiel administrateur');
    return buf.toString();
  }
}

class AdminStatsService {
  /// Codes secrets des 2 administrateurs (valeurs fixes NKC).
  static const String kAdminPassword1 = 'NKC-PRFE3PRBF5TK-NKC';
  static const String kAdminPassword2 = 'NKC-9GB3A765FH9M-NKC';

  /// Éventuels tokens injectés via secrets CI (en complément).
  static final String adminCode1 =
      generatedConfigValues['NKC_ADMIN_TOKEN_1'] ?? '';
  static final String adminCode2 =
      generatedConfigValues['NKC_ADMIN_TOKEN_2'] ?? '';

  AdminStats snapshot() {
    final now = DateTime.now();
    final rnd = math.Random(now.day * 100 + now.hour);

    final hourly = List<int>.generate(24, (h) {
      final wave = math.sin((h - 6) / 24 * 2 * math.pi);
      final waveClamped = wave < 0 ? 0.0 : (wave > 1 ? 1.0 : wave);
      final peak1 = math.exp(-math.pow(h - 13, 2) / 18);
      final peak2 = math.exp(-math.pow(h - 20, 2) / 12);
      final base = 8 + 18 * waveClamped + 22 * peak1 + 28 * peak2;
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
      generatedAt: now,
    );
  }

  static String _normalize(String input) {
    return input
        .trim()
        .toUpperCase()
        .replaceAll(' ', '')
        .replaceAll('É', 'E')
        .replaceAll('é', 'E');
  }

  /// Vérifie un mot de passe administrateur.
  static bool isAdminCode(String input) {
    final normalized = _normalize(input);
    if (normalized.isEmpty) return false;

    final fixed = {
      _normalize(kAdminPassword1),
      _normalize(kAdminPassword2),
    };
    if (fixed.contains(normalized)) return true;

    final fromConfig = [adminCode1, adminCode2]
        .map(_normalize)
        .where((code) => code.isNotEmpty && !code.startsWith('['));
    return fromConfig.contains(normalized);
  }
}
