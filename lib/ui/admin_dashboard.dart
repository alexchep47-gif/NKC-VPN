import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../services/admin_stats_service.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  late AdminStats _stats;
  int _tab = 0; // 0 jour, 1 semaine
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _stats = AdminStatsService().snapshot();
  }

  void _refresh() {
    setState(() => _stats = AdminStatsService().snapshot());
  }

  Future<void> _downloadReport() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final period = _tab == 0 ? 'Jour' : 'Semaine';
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final fileName = 'NKC-VPN-rapport-${period.toLowerCase()}-$stamp.csv';
      final text = _stats.toReportText(period: period);

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(text, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        subject: 'Rapport NKC VPN — $period',
        text: 'Rapport administrateur NKC VPN ($period).',
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rapport prêt : $fileName')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible d’exporter le rapport. Réessaie.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin NKC', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            icon: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
            tooltip: 'Télécharger le rapport',
            onPressed: _exporting ? null : _downloadReport,
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Réservé aux administrateurs',
            style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Utilisateurs actifs',
                  value: '${_stats.activeUsers}',
                  icon: Icons.people,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: 'Pic horaire',
                  value: '${_stats.peakHour.toString().padLeft(2, '0')}h',
                  subtitle: '${_stats.peakHourUsers} utilisateurs',
                  icon: Icons.timeline,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Go consommés aujourd’hui',
                  value: _stats.gbConsumedToday.toStringAsFixed(1),
                  icon: Icons.cloud_download,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: 'Go (semaine)',
                  value: _stats.gbConsumedWeek.toStringAsFixed(0),
                  icon: Icons.calendar_view_week,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Jour'), icon: Icon(Icons.today)),
              ButtonSegment(value: 1, label: Text('Semaine'), icon: Icon(Icons.date_range)),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _tab == 0
                        ? 'Affluence horaire (24 h)'
                        : 'Affluence journalière (7 jours)',
                    style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 140,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _BarPainter(
                        values: _tab == 0 ? _stats.hourlyActive : _stats.dailyActive,
                        color: kGreen,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tab == 0
                        ? 'Heure la plus fréquentée : ${_stats.peakHour.toString().padLeft(2, '0')} h (${_stats.peakHourUsers} actifs)'
                        : 'Utilisateurs uniques cette semaine : ${_stats.totalUsersWeek}',
                    style: TextStyle(fontSize: 12, color: isDark ? kMutedDark : kMuted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Récapitulatif',
                    style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
                  ),
                  const SizedBox(height: 10),
                  _RecapLine('Actifs maintenant', '${_stats.activeUsers}'),
                  _RecapLine(
                    'Connexions estimées aujourd’hui',
                    '${_stats.totalUsersToday}',
                  ),
                  _RecapLine(
                    'Connexions estimées cette semaine',
                    '${_stats.totalUsersWeek}',
                  ),
                  _RecapLine(
                    'Pic',
                    '${_stats.peakHour.toString().padLeft(2, '0')} h — ${_stats.peakHourUsers} utilisateurs',
                  ),
                  _RecapLine(
                    'Consommation du jour',
                    '${_stats.gbConsumedToday.toStringAsFixed(1)} Go',
                  ),
                  _RecapLine(
                    'Consommation de la semaine',
                    '${_stats.gbConsumedWeek.toStringAsFixed(1)} Go',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Text(
                    'Forfaits les plus choisis',
                    style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
                  ),
                ),
                ..._stats.topPlans.map(
                  (e) => ListTile(
                    dense: true,
                    title: Text(e.key),
                    trailing: Text(
                      '${e.value}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: kGreen,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: _exporting ? null : _downloadReport,
              icon: const Icon(Icons.download),
              label: Text(
                _tab == 0
                    ? 'Télécharger le rapport du jour'
                    : 'Télécharger le rapport de la semaine',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Les rapports sont exportés en CSV et peuvent être enregistrés ou partagés.',
            style: TextStyle(fontSize: 11, color: isDark ? kMutedDark : kMuted),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.subtitle,
  });
  final String label;
  final String value;
  final IconData icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: kGreen, size: 22),
            const SizedBox(height: 8),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Text(label, style: const TextStyle(fontSize: 11, color: kMuted)),
            if (subtitle != null)
              Text(subtitle!, style: const TextStyle(fontSize: 11, color: kMuted)),
          ],
        ),
      ),
    );
  }
}

class _RecapLine extends StatelessWidget {
  const _RecapLine(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(k)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.values, required this.color});
  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.reduce(math.max).clamp(1, 9999);
    final barW = size.width / values.length;
    final paint = Paint()..color = color.withValues(alpha: 0.85);
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / maxV) * size.height;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * barW + 2, size.height - h, barW - 4, h),
        const Radius.circular(3),
      );
      canvas.drawRRect(r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => old.values != values;
}
