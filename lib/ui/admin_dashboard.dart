import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../services/admin_stats_service.dart';
import '../services/admin_user_service.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage>
    with SingleTickerProviderStateMixin {
  late AdminStats _stats;
  int _statsTab = 0; // 0 jour, 1 semaine
  bool _exporting = false;
  late TabController _tabs;
  List<AdminUserRecord> _users = [];

  static const _plans = <(String, double, int)>[
    ('TEST 1 Go', 1, 1),
    ('FLASH 1 Go', 1, 1),
    ('FLASH 3 Go', 3, 3),
    ('BEST SELLER 5 Go', 5, 3),
    ('SEMAINE 5 Go', 5, 7),
    ('SEMAINE + 10 Go', 10, 7),
    ('NKC MOIS 15 Go', 15, 30),
    ('NKC MOIS 30 Go', 30, 30),
    ('NKC MOIS 60 Go', 60, 30),
    ('NKC MOIS 100 Go', 100, 30),
    ('NKC ILLIMITÉ', 150, 30),
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _stats = AdminStatsService().snapshot();
    _loadUsers();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    await AdminUserService.instance.load();
    if (!mounted) return;
    setState(() => _users = AdminUserService.instance.users);
  }

  void _refresh() {
    setState(() => _stats = AdminStatsService().snapshot());
    _loadUsers();
  }

  Future<void> _downloadStatsReport() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final period = _statsTab == 0 ? 'Jour' : 'Semaine';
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
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export impossible. Réessaie.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _downloadTokensReport() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await AdminUserService.instance.load();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final fileName = 'NKC-VPN-tokens-$stamp.csv';
      final text = AdminUserService.instance.tokensReportCsv();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(text, flush: true);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        subject: 'Tokens NKC VPN',
        text: 'Liste des tokens utilisateurs NKC VPN.',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export tokens : $fileName')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export tokens impossible.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _confirmRevoke(AdminUserRecord u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Révoquer ce token ?'),
        content: Text(
          'Le token sera bloqué et le forfait coupé.\n\n${u.token}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Révoquer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await AdminUserService.instance.revokeToken(u.token);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(done ? 'Token révoqué.' : 'Token introuvable.'),
      ),
    );
    await _loadUsers();
  }

  Future<void> _activatePlanDialog({String? presetToken}) async {
    final tokenCtrl = TextEditingController(text: presetToken ?? '');
    var selected = _plans[3]; // BEST SELLER by default

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Activer un forfait'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Activation admin sans paiement. Le forfait s’applique '
                  'immédiatement si le token est sur cet appareil.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Token utilisateur',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<(String, double, int)>(
                  value: selected,
                  decoration: const InputDecoration(
                    labelText: 'Forfait',
                    border: OutlineInputBorder(),
                  ),
                  items: _plans
                      .map(
                        (p) => DropdownMenuItem(
                          value: p,
                          child: Text(
                            '${p.$1} · ${p.$2.toStringAsFixed(0)} Go · ${p.$3} j',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selected = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Activer'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final token = tokenCtrl.text.trim();
    if (token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Token requis.')),
      );
      return;
    }
    final done = await AdminUserService.instance.activatePlan(
      token: token,
      planName: selected.$1,
      gb: selected.$2,
      days: selected.$3,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done
              ? 'Forfait « ${selected.$1} » activé pour ce token.'
              : 'Échec (token peut-être révoqué).',
        ),
      ),
    );
    await _loadUsers();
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
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: kGreen,
          unselectedLabelColor: isDark ? kMutedDark : kMuted,
          tabs: const [
            Tab(text: 'Stats'),
            Tab(text: 'Tokens'),
            Tab(text: 'Actions'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildStatsTab(isDark, titleColor),
          _buildTokensTab(isDark, titleColor),
          _buildActionsTab(isDark, titleColor),
        ],
      ),
    );
  }

  Widget _buildStatsTab(bool isDark, Color titleColor) {
    return ListView(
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
            ButtonSegment(
              value: 1,
              label: Text('Semaine'),
              icon: Icon(Icons.date_range),
            ),
          ],
          selected: {_statsTab},
          onSelectionChanged: (s) => setState(() => _statsTab = s.first),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statsTab == 0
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
                      values: _statsTab == 0
                          ? _stats.hourlyActive
                          : _stats.dailyActive,
                      color: kGreen,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            onPressed: _exporting ? null : _downloadStatsReport,
            icon: const Icon(Icons.download),
            label: Text(
              _statsTab == 0
                  ? 'Télécharger rapport du jour'
                  : 'Télécharger rapport de la semaine',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTokensTab(bool isDark, Color titleColor) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_users.length} token(s)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _exporting ? null : _downloadTokensReport,
                icon: const Icon(Icons.download, size: 18),
                label: const Text('CSV'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _users.isEmpty
              ? Center(
                  child: Text(
                    'Aucun token enregistré pour le moment.\n'
                    'Les tokens s’ajoutent à l’ouverture de l’app.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: isDark ? kMutedDark : kMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: _users.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final u = _users[i];
                    return Card(
                      child: ListTile(
                        title: Text(
                          u.token,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          u.revoked
                              ? 'RÉVOQUÉ'
                              : (u.isActive
                                  ? '${u.planName ?? 'Forfait'} · actif'
                                  : (u.planName ?? 'Sans forfait')),
                          style: TextStyle(
                            color: u.revoked
                                ? Colors.red
                                : (u.isActive ? kGreen : kMuted),
                            fontSize: 12,
                          ),
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'revoke') await _confirmRevoke(u);
                            if (v == 'unrevoke') {
                              await AdminUserService.instance
                                  .unrevokeToken(u.token);
                              await _loadUsers();
                            }
                            if (v == 'activate') {
                              await _activatePlanDialog(presetToken: u.token);
                            }
                            if (v == 'copy') {
                              // ignore: use_build_context_synchronously
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Utilise Appuyer long pour copier'),
                                ),
                              );
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'activate',
                              child: Text('Activer forfait'),
                            ),
                            if (!u.revoked)
                              const PopupMenuItem(
                                value: 'revoke',
                                child: Text('Révoquer'),
                              ),
                            if (u.revoked)
                              const PopupMenuItem(
                                value: 'unrevoke',
                                child: Text('Lever la révocation'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildActionsTab(bool isDark, Color titleColor) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Actions administrateur',
          style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.verified, color: kGreen),
                title: const Text('Activer un forfait'),
                subtitle: const Text('Sans paiement — par token'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _activatePlanDialog(),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.download, color: kGreen),
                title: const Text('Télécharger rapport stats'),
                onTap: _downloadStatsReport,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.list_alt, color: kGreen),
                title: const Text('Télécharger liste des tokens'),
                onTap: _downloadTokensReport,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Les mots de passe admin sont fixes et ne s’affichent pas ici. '
          'Seul un administrateur peut ouvrir cet écran.',
          style: TextStyle(fontSize: 12, color: isDark ? kMutedDark : kMuted),
        ),
      ],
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
