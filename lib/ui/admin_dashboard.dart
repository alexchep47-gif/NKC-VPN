import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/admin_user_service.dart';
import '../services/report_export_service.dart';

class _AdminPlan {
  const _AdminPlan(this.name, this.gb, this.days);
  final String name;
  final double gb;
  final int days;
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  int _section = 0;
  bool _exporting = false;
  List<AdminUserRecord> _users = const [];

  static const _plans = <_AdminPlan>[
    _AdminPlan('TEST 1 Go', 1, 1),
    _AdminPlan('FLASH 1 Go', 1, 1),
    _AdminPlan('FLASH 3 Go', 3, 3),
    _AdminPlan('BEST SELLER 5 Go', 5, 3),
    _AdminPlan('SEMAINE 5 Go', 5, 7),
    _AdminPlan('SEMAINE + 10 Go', 10, 7),
    _AdminPlan('NKC MOIS 15 Go', 15, 30),
    _AdminPlan('NKC MOIS 30 Go', 30, 30),
    _AdminPlan('NKC MOIS 60 Go', 60, 30),
    _AdminPlan('NKC MOIS 100 Go', 100, 30),
    _AdminPlan('NKC ILLIMITÉ', 150, 30),
  ];

  /// Valeurs de bande passante sélectionnables (Mb/s). null = illimitée.
  static const _bwChoices = <double?>[null, 1, 2, 5, 10, 20, 50, 100];

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    await AdminUserService.instance.load();
    if (!mounted) return;
    setState(() => _users = AdminUserService.instance.users);
  }

  String _realReportBody() {
    final active = _users.where((u) => u.isActive).length;
    final revoked = _users.where((u) => u.revoked).length;
    final buf = StringBuffer();
    buf.writeln('NKC VPN — Rapport administrateur (données réelles locales)');
    buf.writeln('Généré: ${DateTime.now().toIso8601String()}');
    buf.writeln('Tokens enregistrés: ${_users.length}');
    buf.writeln('Actifs: $active');
    buf.writeln('Révoqués: $revoked');
    buf.writeln('');
    buf.writeln(AdminUserService.instance.tokensReportCsv());
    return buf.toString();
  }

  Future<void> _export({required bool asPdf}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final body = _realReportBody();
      const title = 'Rapport NKC VPN';
      if (asPdf) {
        await ReportExportService.instance.sharePdf(title: title, body: body);
      } else {
        await ReportExportService.instance.shareImage(title: title, body: body);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export impossible.')),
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
        content: Text('Le token sera bloqué.\n\n${u.token}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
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
    await AdminUserService.instance.revokeToken(u.token);
    await _loadUsers();
  }

  Future<void> _activatePlanDialog({String? presetToken}) async {
    final tokenCtrl = TextEditingController(text: presetToken ?? '');
    var selectedIndex = 3;
    double? bandwidthMbps;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Activer un forfait'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Token utilisateur',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: selectedIndex,
                  decoration: const InputDecoration(
                    labelText: 'Forfait',
                    border: OutlineInputBorder(),
                  ),
                  items: List.generate(_plans.length, (i) {
                    final p = _plans[i];
                    return DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${p.name} · ${p.gb.toStringAsFixed(0)} Go',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedIndex = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<double?>(
                  initialValue: bandwidthMbps,
                  decoration: InputDecoration(
                    labelText: S.bandwidthLimit,
                    border: const OutlineInputBorder(),
                  ),
                  items: _bwChoices
                      .map(
                        (b) => DropdownMenuItem<double?>(
                          value: b,
                          child: Text(
                            b == null
                                ? S.unlimitedBw
                                : '${b.toStringAsFixed(0)} Mb/s',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setLocal(() => bandwidthMbps = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(S.cancel),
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
    if (token.isEmpty) return;
    final plan = _plans[selectedIndex];
    final done = await AdminUserService.instance.activatePlan(
      token: token,
      planName: plan.name,
      gb: plan.gb,
      days: plan.days,
      bandwidthMbps: bandwidthMbps,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done
              ? 'Forfait « ${plan.name} » activé${bandwidthMbps == null ? '' : ' · ${bandwidthMbps!.toStringAsFixed(0)} Mb/s'}.'
              : 'Échec activation.',
        ),
      ),
    );
    await _loadUsers();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final active = _users.where((u) => u.isActive).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin NKC', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadUsers),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Stats')),
                ButtonSegment(value: 1, label: Text('Tokens')),
                ButtonSegment(value: 2, label: Text('Actions')),
              ],
              selected: {_section},
              onSelectionChanged: (s) => setState(() => _section = s.first),
            ),
          ),
          Expanded(
            child: _section == 0
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        S.noServerData,
                        style: TextStyle(
                          color: isDark ? kMutedDark : kMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _StatCard(
                              label: 'Tokens locaux',
                              value: '${_users.length}',
                              icon: Icons.vpn_key,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _StatCard(
                              label: 'Actifs',
                              value: '$active',
                              icon: Icons.people,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _exporting ? null : () => _export(asPdf: true),
                        icon: const Icon(Icons.picture_as_pdf),
                        label: Text(S.downloadPdf),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed:
                            _exporting ? null : () => _export(asPdf: false),
                        icon: const Icon(Icons.image),
                        label: Text(S.downloadImage),
                      ),
                    ],
                  )
                : _section == 1
                    ? _buildTokens(isDark, titleColor)
                    : _buildActions(titleColor),
          ),
        ],
      ),
    );
  }

  Widget _buildTokens(bool isDark, Color titleColor) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            '${_users.length} token(s)',
            style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
          ),
        ),
        Expanded(
          child: _users.isEmpty
              ? Center(
                  child: Text(
                    'Aucun token local.',
                    style: TextStyle(color: isDark ? kMutedDark : kMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: _users.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final u = _users[i];
                    final bw = u.bandwidthMbps == null
                        ? S.unlimitedBw
                        : '${u.bandwidthMbps!.toStringAsFixed(0)} Mb/s';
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
                                  ? '${u.planName ?? 'Forfait'} · $bw'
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
                                child: Text('Lever révocation'),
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

  Widget _buildActions(Color titleColor) {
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
                subtitle: Text(S.bandwidthLimit),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _activatePlanDialog(),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf, color: kGreen),
                title: Text(S.downloadPdf),
                onTap: () => _export(asPdf: true),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.image, color: kGreen),
                title: Text(S.downloadImage),
                onTap: () => _export(asPdf: false),
              ),
            ],
          ),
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
  });
  final String label;
  final String value;
  final IconData icon;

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
          ],
        ),
      ),
    );
  }
}
