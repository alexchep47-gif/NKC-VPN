import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/admin_stats_service.dart';
import '../services/admin_user_service.dart';
import '../services/nkc_api_client.dart';
import '../services/report_export_service.dart';

class _AdminPlan {
  const _AdminPlan(this.name, this.gb, this.days, {this.unlimited = false});
  final String name;
  final double gb;
  final int days;
  final bool unlimited;
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  int _section = 0;
  bool _exporting = false;
  bool _loading = false;
  List<AdminUserRecord> _users = const [];
  AdminStats? _stats;
  int _quotaSyncSeconds = 60;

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
    _AdminPlan('NKC ILLIMITÉ', 0, 30, unlimited: true),
  ];

  /// Bande passante obligatoire (Mb/s) — pas d’option « illimitée ».
  static const _bwChoices = <double>[1, 2, 5, 10, 20, 50, 100];

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    AdminStatsService.instance.logout();
    AdminUserService.instance.clear();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await AdminUserService.instance.load();
      final stats = await AdminStatsService.instance.loadStats();
      final syncSeconds = await AdminStatsService.instance.loadQuotaSyncSeconds();
      if (!mounted) return;
      setState(() {
        _users = AdminUserService.instance.users;
        _stats = stats;
        _quotaSyncSeconds = syncSeconds;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _export({required bool asPdf}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      if (asPdf) {
        await ReportExportService.instance.sharePdfFromUsers(users: _users);
      } else {
        await ReportExportService.instance.shareImageFromUsers(users: _users);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.exportFailed)),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _confirmRevoke(AdminUserRecord u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.revokeToken),
        content: Text('${S.tokenBlocked}\n\n${u.token}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.revoke),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await AdminUserService.instance.revokeToken(u.id);
      await _loadUsers();
    } on NkcApiException catch (error) {
      _showAdminError(error.message);
    }
  }

  Future<void> _confirmResetDevice(AdminUserRecord user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.isEn ? 'Reset device binding?' : 'Réinitialiser l’appareil ?'),
        content: Text(S.isEn
            ? 'This will disconnect the currently bound device. The account can bind to another device at next login.'
            : 'Cela déconnectera l’appareil associé. Le compte pourra être lié à un autre appareil lors de sa prochaine connexion.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(S.enter)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await AdminUserService.instance.resetDevice(user.id);
      await _loadUsers();
    } on NkcApiException catch (error) {
      _showAdminError(error.message);
    }
  }

  void _showAdminError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _logoutAdmin() {
    AdminStatsService.instance.logout();
    AdminUserService.instance.clear();
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  Future<void> _activatePlanDialog({AdminUserRecord? preset}) async {
    final tokenCtrl = TextEditingController();
    var selectedIndex = 3;
    var bandwidthMbps = 10.0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(S.activatePlan),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (preset == null)
                  TextField(
                    controller: tokenCtrl,
                    decoration: InputDecoration(
                      labelText: S.userToken,
                      border: const OutlineInputBorder(),
                    ),
                  )
                else
                  Text('${S.userToken} : ${preset.token}'),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: selectedIndex,
                  decoration: InputDecoration(
                    labelText: S.planLabel,
                    border: const OutlineInputBorder(),
                  ),
                  items: List.generate(_plans.length, (i) {
                    final p = _plans[i];
                    final label = p.unlimited
                        ? '${p.name} · ${S.unlimited}'
                        : '${p.name} · ${p.gb.toStringAsFixed(0)} Go';
                    return DropdownMenuItem(
                      value: i,
                      child: Text(label, overflow: TextOverflow.ellipsis),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedIndex = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<double>(
                  initialValue: bandwidthMbps,
                  decoration: InputDecoration(
                    labelText: S.bandwidthLimit,
                    border: const OutlineInputBorder(),
                  ),
                  items: _bwChoices
                      .map(
                        (b) => DropdownMenuItem<double>(
                          value: b,
                          child: Text('${b.toStringAsFixed(0)} Mb/s'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => bandwidthMbps = v);
                  },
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
              child: Text(S.activate),
            ),
          ],
        ),
      ),
    );
    final token = tokenCtrl.text.trim();
    tokenCtrl.dispose();
    if (ok != true) return;
    if (preset == null && token.isEmpty) return;
    final plan = _plans[selectedIndex];
    var done = false;
    try {
      done = await AdminUserService.instance.activatePlan(
        token: preset == null ? token : null,
        tokenId: preset?.id,
        planName: plan.name,
        gb: plan.unlimited ? 9999 : plan.gb,
        days: plan.days,
        bandwidthMbps: bandwidthMbps,
      );
    } on NkcApiException catch (error) {
      _showAdminError(error.message);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done
              ? '${plan.name} · ${bandwidthMbps.toStringAsFixed(0)} Mb/s'
              : S.exportFailed,
        ),
      ),
    );
    await _loadUsers();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final active = _stats?.activeUsers ?? _users.where((u) => u.isActive).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Admin NKC',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
        actions: [
          IconButton(
            tooltip: S.isEn ? 'Log out' : 'Déconnexion admin',
            icon: const Icon(Icons.logout),
            onPressed: _logoutAdmin,
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadUsers),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 0, label: Text(S.isEn ? 'Stats' : 'Stats')),
                ButtonSegment(value: 1, label: Text(S.isEn ? 'Tokens' : 'Tokens')),
                ButtonSegment(value: 2, label: Text(S.isEn ? 'Actions' : 'Actions')),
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
                        S.isEn ? 'Live server usage' : 'Utilisation réelle du serveur',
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
                              label: S.isEn ? 'Server accounts' : 'Comptes serveur',
                              value: '${_stats?.totalUsers ?? _users.length}',
                              icon: Icons.vpn_key,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _StatCard(
                              label: S.activeUsers,
                              value: '$active',
                              icon: Icons.people,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _StatCard(
                              label: S.isEn ? 'GB today' : 'Go aujourd’hui',
                              value: (_stats?.gbConsumedToday ?? 0).toStringAsFixed(2),
                              icon: Icons.south,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _StatCard(
                              label: S.isEn ? 'GB this week' : 'Go cette semaine',
                              value: (_stats?.gbConsumedWeek ?? 0).toStringAsFixed(2),
                              icon: Icons.data_usage,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${S.isEn ? 'Quota sync' : 'Sync quotas'} : ${_stats?.quotaSyncSeconds ?? _quotaSyncSeconds} s',
                        style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _exporting ? null : () => _export(asPdf: true),
                        icon: const Icon(Icons.description),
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
                    S.noLocalToken,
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
                        ? '—'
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
                              ? S.revoked
                              : (u.isActive
                                  ? '${u.planName ?? S.planLabel} · $bw'
                                      '${u.throttled ? (S.isEn ? ' · slowed (data used up)' : ' · ralenti (données épuisées)') : ''}'
                                      '${u.slowsDownAfterQuota ? (S.isEn ? ' · slows down at quota' : ' · ralentit au quota') : ''}'
                                  : (u.planName ?? S.noPlanShort)),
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
                              try {
                                await AdminUserService.instance.unrevokeToken(u.id);
                                await _loadUsers();
                              } on NkcApiException catch (error) {
                                _showAdminError(error.message);
                              }
                            }
                            if (v == 'reset-device') {
                              await _confirmResetDevice(u);
                            }
                            if (v == 'activate') {
                              await _activatePlanDialog(preset: u);
                            }
                            if (v == 'bandwidth') {
                              await _setBandwidthDialog(u);
                            }
                            if (v == 'quota-policy') {
                              await _setQuotaPolicyDialog(u);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'activate',
                              child: Text(S.activatePlan),
                            ),
                            if (u.isActive)
                              PopupMenuItem(
                                value: 'bandwidth',
                                child: Text(S.isEn ? 'Change speed limit' : 'Changer le débit'),
                              ),
                            if (!u.revoked)
                              PopupMenuItem(
                                value: 'quota-policy',
                                child: Text(S.isEn ? 'When data runs out…' : 'Quand les données sont épuisées…'),
                              ),
                            if (!u.revoked)
                              PopupMenuItem(
                                value: 'revoke',
                                child: Text(S.revoke),
                              ),
                            if (u.revoked)
                              PopupMenuItem(
                                value: 'unrevoke',
                                child: Text(S.unrevoke),
                              ),
                            PopupMenuItem(
                              value: 'reset-device',
                              child: Text(S.isEn ? 'Reset device binding' : 'Réinitialiser l’appareil'),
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

  Future<void> _setBandwidthDialog(AdminUserRecord user) async {
    var chosen = user.bandwidthMbps ?? 10.0;
    if (!_bwChoices.contains(chosen)) chosen = 10.0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(S.isEn ? 'Speed limit' : 'Débit maximal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user.token, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              DropdownButtonFormField<double>(
                initialValue: chosen,
                decoration: InputDecoration(labelText: S.bandwidthLimit),
                items: [
                  for (final b in _bwChoices)
                    DropdownMenuItem(value: b, child: Text('${b.toStringAsFixed(0)} Mb/s')),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => chosen = v);
                },
              ),
              const SizedBox(height: 8),
              Text(
                S.isEn
                    ? 'Applies at once, in both directions. Quota and expiry do not change.'
                    : 'Appliqué tout de suite, à l’envoi et à la réception. Le forfait et son échéance ne changent pas.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(S.isEn ? 'Apply' : 'Appliquer')),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await AdminUserService.instance.setBandwidth(user.id, chosen);
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(S.isEn
            ? 'Speed limit set to ${chosen.toStringAsFixed(0)} Mb/s'
            : 'Débit fixé à ${chosen.toStringAsFixed(0)} Mb/s'),
      ));
    } on NkcApiException catch (error) {
      _showAdminError(error.message);
    }
  }

  Future<void> _setQuotaPolicyDialog(AdminUserRecord user) async {
    var chosen = user.quotaPolicy == 'throttle' ? 'throttle' : 'suspend';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(S.isEn ? 'When data runs out' : 'Quand les données sont épuisées'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user.token, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: chosen,
                items: [
                  DropdownMenuItem(
                    value: 'suspend',
                    child: Text(S.isEn ? 'Cut the connection' : 'Couper la connexion'),
                  ),
                  DropdownMenuItem(
                    value: 'throttle',
                    child: Text(S.isEn ? 'Slow down to 1 Mb/s' : 'Ralentir à 1 Mb/s'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => chosen = v);
                },
              ),
              const SizedBox(height: 8),
              Text(
                S.isEn
                    ? 'Applies at once. Renewing the plan gives back its full speed.'
                    : 'Appliqué tout de suite. Le renouvellement du forfait rend la vitesse normale.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(S.isEn ? 'Apply' : 'Appliquer')),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await AdminUserService.instance.setQuotaPolicy(user.id, chosen);
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(chosen == 'throttle'
            ? (S.isEn ? 'This account will slow down when its data runs out' : 'Ce compte sera ralenti quand ses données seront épuisées')
            : (S.isEn ? 'This account will be cut off when its data runs out' : 'Ce compte sera coupé quand ses données seront épuisées')),
      ));
    } on NkcApiException catch (error) {
      _showAdminError(error.message);
    }
  }

  Widget _buildActions(Color titleColor) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          S.adminActions,
          style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.verified, color: kGreen),
                title: Text(S.activatePlan),
                subtitle: Text(S.bandwidthLimit),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _activatePlanDialog(),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.timer_outlined, color: kGreen),
                title: Text(S.isEn ? 'Quota sync frequency' : 'Fréquence de synchronisation'),
                subtitle: Text('$_quotaSyncSeconds s'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _setQuotaSyncFrequency,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.description, color: kGreen),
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

  Future<void> _setQuotaSyncFrequency() async {
    var selected = _quotaSyncSeconds;
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(S.isEn ? 'Quota sync frequency' : 'Fréquence de synchronisation'),
          content: DropdownButtonFormField<int>(
            initialValue: selected,
            items: [10, 30, 60, 120, 300, 600, 1800, 3600]
                .map((seconds) => DropdownMenuItem(value: seconds, child: Text('$seconds s')))
                .toList(),
            onChanged: (seconds) {
              if (seconds != null) setLocal(() => selected = seconds);
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.cancel)),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: Text(S.isEn ? 'Save' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (value == null) return;
    try {
      final saved = await AdminStatsService.instance.updateQuotaSyncSeconds(value);
      if (!mounted) return;
      setState(() => _quotaSyncSeconds = saved);
      await _loadUsers();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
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
