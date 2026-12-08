import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../domain/plan.dart';
import '../l10n/app_strings.dart';
import '../services/admin_user_service.dart';
import '../services/plan_catalog_service.dart';
import '../services/report_export_service.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  int _section = 0;
  bool _exporting = false;
  List<AdminUserRecord> _users = const [];
  List<Plan> _plans = const [];

  /// Bande passante obligatoire (Mb/s) — pas d’option « illimitée ».
  static const _bwChoices = <double>[1, 2, 5, 10, 20, 50, 100];

  @override
  void initState() {
    super.initState();
    _loadUsers();
    _loadPlans();
  }

  Future<void> _loadPlans() async {
    try {
      final plans = await PlanCatalogService.instance.loadPlans();
      if (mounted) setState(() => _plans = plans);
    } catch (_) {
      if (mounted) setState(() => _plans = const []);
    }
  }

  Future<void> _loadUsers() async {
    await AdminUserService.instance.load();
    if (!mounted) return;
    setState(() => _users = AdminUserService.instance.users);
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
    await AdminUserService.instance.revokeToken(u.token);
    await _loadUsers();
  }

  Future<void> _activatePlanDialog({String? presetToken}) async {
    if (_plans.isEmpty) await _loadPlans();
    if (_plans.isEmpty || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.plansUnavailable)),
        );
      }
      return;
    }

    final tokenCtrl = TextEditingController(text: presetToken ?? '');
    final apiKeyCtrl = TextEditingController();
    var selectedPlanId = _plans
        .firstWhere((plan) => plan.featured && !plan.unlimited,
            orElse: () => _plans.first)
        .id;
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
                TextField(
                  controller: tokenCtrl,
                  decoration: InputDecoration(
                    labelText: S.userToken,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: apiKeyCtrl,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: S.adminApiKey,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    S.adminApiKeyHint,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedPlanId,
                  decoration: InputDecoration(
                    labelText: S.planLabel,
                    border: const OutlineInputBorder(),
                  ),
                  items: _plans
                      .map(
                        (plan) => DropdownMenuItem<String>(
                          value: plan.id,
                          child: Text(
                            '${plan.displayName} · ${plan.gbLabel} · ${plan.durationLabel} · ${plan.priceLabel}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setLocal(() => selectedPlanId = value);
                    }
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
                        (bandwidth) => DropdownMenuItem<double>(
                          value: bandwidth,
                          child: Text('${bandwidth.toStringAsFixed(0)} Mb/s'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setLocal(() => bandwidthMbps = value);
                    }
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
    final adminApiKey = apiKeyCtrl.text.trim();
    tokenCtrl.dispose();
    apiKeyCtrl.dispose();
    if (ok != true || !mounted) return;
    if (token.isEmpty || adminApiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.activationFailed)),
      );
      return;
    }

    final plan = _plans.firstWhere(
      (candidate) => candidate.id == selectedPlanId,
      orElse: () => _plans.first,
    );
    final done = await AdminUserService.instance.activatePlan(
      token: token,
      adminApiKey: adminApiKey,
      planName: plan.name,
      gb: plan.unlimited ? 0 : plan.gb,
      days: plan.days,
      bandwidthMbps: bandwidthMbps,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done
              ? '${plan.displayName} · ${plan.priceLabel} · ${bandwidthMbps.toStringAsFixed(0)} Mb/s'
              : S.activationFailed,
        ),
      ),
    );
    if (done) await _loadUsers();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final active = _users.where((u) => u.isActive).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Admin NKC',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
        actions: [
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
                              label: S.localTokens,
                              value: '${_users.length}',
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
                              await AdminUserService.instance
                                  .unrevokeToken(u.token);
                              await _loadUsers();
                            }
                            if (v == 'activate') {
                              await _activatePlanDialog(presetToken: u.token);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'activate',
                              child: Text(S.activatePlan),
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
