import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/bandwidth_monitor.dart';
import '../services/notification_service.dart';
import '../services/session_sync_service.dart';
import '../services/vpn_service.dart';
import '../services/wg_keypair_service.dart';
import 'bandwidth_wave.dart';
import 'plan_confirm.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.token});
  final String token;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool connected = VpnService.instance.isConnected;
  double remainingGb = 0;
  double usedGb = 0;
  double totalGb = 0;
  String? expiresAt;
  String? planName;
  bool hasActivePlan = false;
  bool _quotaNotified = false;
  bool _expiredNotified = false;
  final VpnService _vpnService = VpnService.instance;
  bool _vpnActionInProgress = false;
  Timer? _planPoll;

  bool get _isUnlimitedPlan {
    final n = (planName ?? '').toUpperCase();
    return n.contains('ILLIMIT') || n.contains('UNLIMIT') || remainingGb >= 500;
  }

  @override
  void initState() {
    super.initState();
    _vpnService.refresh();
    _refreshFromServer();
    _vpnService.addListener(_onVpnStateChanged);
    BandwidthMonitor.instance.addListener(_onBw);
    _planPoll = Timer.periodic(const Duration(seconds: 8), (_) => _refreshFromServer());
  }

  void _onBw() {
    if (mounted) setState(() {});
  }

  void _onVpnStateChanged() {
    if (mounted) setState(() => connected = _vpnService.isConnected);
  }

  @override
  void dispose() {
    _planPoll?.cancel();
    _vpnService.removeListener(_onVpnStateChanged);
    BandwidthMonitor.instance.removeListener(_onBw);
    super.dispose();
  }

  Future<void> _refreshFromServer() async {
    await SessionSyncService.instance.sync(widget.token);
    await _loadPlanState();
  }

  Future<void> _loadPlanState() async {
    final prefs = await SharedPreferences.getInstance();
    final remaining = prefs.getDouble('nkc_remaining_gb') ?? 0;
    final used = prefs.getDouble('nkc_used_gb') ?? 0;
    final total = prefs.getDouble('nkc_total_gb') ?? (remaining + used);
    final exp = prefs.getString('nkc_expires_at');
    final name = prefs.getString('nkc_plan_name');
    final active = prefs.getBool('nkc_has_plan') ?? false;
    final just = prefs.getBool('nkc_plan_just_activated') ?? false;
    if (just) {
      await prefs.setBool('nkc_plan_just_activated', false);
    }
    if (!mounted) return;
    setState(() {
      remainingGb = remaining;
      usedGb = used;
      totalGb = total > 0 ? total : (remaining + used);
      expiresAt = exp;
      planName = name;
      hasActivePlan = active;
    });
    await _evaluateQuotaNotifications();
  }

  Future<void> _evaluateQuotaNotifications() async {
    if (!hasActivePlan || _isUnlimitedPlan) return;
    if (expiresAt != null) {
      try {
        final parts = expiresAt!.split('/');
        if (parts.length >= 3) {
          final d = DateTime(
            int.parse(parts[2].split(' ').first),
            int.parse(parts[1]),
            int.parse(parts[0]),
          );
          if (d.isBefore(DateTime.now()) && !_expiredNotified) {
            _expiredNotified = true;
            await NkcNotifications.instance.showPlanExpired();
          }
        }
      } catch (_) {}
    }
    final tot = totalGb <= 0 ? (remainingGb + usedGb) : totalGb;
    if (tot > 0 && usedGb / tot >= 0.5 && !_quotaNotified) {
      _quotaNotified = true;
      await NkcNotifications.instance.showQuotaHalf();
    }
  }

  Future<void> _toggleVpn() async {
    if (_vpnActionInProgress) return;

    if (connected) {
      final stopped = await _vpnService.disconnect();
      if (!stopped) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                S.isEn
                    ? 'Could not stop the VPN tunnel.'
                    : 'Impossible d’arrêter le tunnel VPN.',
              ),
            ),
          );
        }
        return;
      }
      if (mounted) setState(() => connected = false);
      BandwidthMonitor.instance.stop();
      await NkcNotifications.instance.showVpnStopped();
      return;
    }

    setState(() => _vpnActionInProgress = true);
    try {
      await SessionSyncService.instance.sync(widget.token);
      await _loadPlanState();

      if (!SessionSyncService.instance.canConnect && !hasActivePlan) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              S.isEn
                  ? 'No active plan. Choose a plan first.'
                  : 'Ton forfait est expiré ou absent. Choisis un forfait.',
            ),
          ),
        );
        return;
      }

      final priv = WgKeypairService.instance.privateKey;
      if (priv == null || priv.isEmpty) {
        await WgKeypairService.instance.loadOrCreate();
      }
      final privateKey = WgKeypairService.instance.privateKey;
      if (privateKey == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              S.isEn
                  ? 'Could not generate WireGuard keys on this device.'
                  : 'Impossible de générer les clés WireGuard sur cet appareil.',
            ),
          ),
        );
        return;
      }

      final conf = SessionSyncService.instance.buildConfigFile(privateKey);
      if (conf == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              S.isEn
                  ? 'No tunnel config yet. Wait for admin activation.'
                  : 'Pas encore de config tunnel. Attends l’activation admin.',
            ),
          ),
        );
        return;
      }

      final started = await _vpnService.connect(wgConfig: conf);
      if (started) {
        BandwidthMonitor.instance.start();
        await NkcNotifications.instance.showVpnStarted();
      } else if (mounted) {
        setState(() => connected = false);
        BandwidthMonitor.instance.stop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => connected = false);
        BandwidthMonitor.instance.stop();
      }
    } finally {
      if (mounted) setState(() => _vpnActionInProgress = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final bw = BandwidthMonitor.instance;
    final remainingLabel = hasActivePlan
        ? S.formatGb(remainingGb, unlimited: _isUnlimitedPlan)
        : '—';

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(kLogoAsset, width: 36, height: 36, fit: BoxFit.cover),
            ),
            const SizedBox(width: 8),
            Text(
              'NKC VPN',
              style: TextStyle(fontWeight: FontWeight.w800, color: titleColor, fontSize: 20),
            ),
            const SizedBox(width: 10),
            _StatusPill(connected: connected),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasActivePlan ? S.remainingGb : S.noPlan,
                    style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                  ),
                  if (hasActivePlan && planName != null) ...[
                    const SizedBox(height: 4),
                    Text(planName!, style: TextStyle(fontWeight: FontWeight.w600, color: titleColor)),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    remainingLabel,
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: titleColor),
                  ),
                  if (hasActivePlan && !_isUnlimitedPlan) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: remainingGb / (remainingGb + usedGb).clamp(0.01, 999),
                        minHeight: 8,
                        backgroundColor: Colors.grey.shade200,
                        color: kGreen,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      expiresAt != null ? '${S.expiresOn} $expiresAt' : '',
                      style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                    ),
                  ],
                  if (hasActivePlan && _isUnlimitedPlan) ...[
                    const SizedBox(height: 8),
                    Text(
                      expiresAt != null ? '${S.expiresOn} $expiresAt' : '',
                      style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          BandwidthWave(
            active: connected && hasActivePlan,
            downloadMbps: bw.downloadMbps,
            uploadMbps: bw.uploadMbps,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    connected ? S.connected : S.disconnected,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: titleColor),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _vpnActionInProgress ? null : _toggleVpn,
                      style: FilledButton.styleFrom(
                        backgroundColor: connected ? Colors.red.shade600 : kNightBlue,
                        minimumSize: const Size(double.infinity, 52),
                      ),
                      child: Text(
                        connected ? S.disconnect : S.connect,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(S.featured, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: titleColor)),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              title: Text(
                'BEST SELLER 5 ${S.dataUnit}',
                style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
              ),
              subtitle: Text('${S.day(30)} • 500 F'),
              trailing: Icon(Icons.chevron_right, color: titleColor),
              onTap: () => showPlanConfirm(
                context,
                'BEST SELLER 5 ${S.dataUnit}',
                '500 F',
                S.day(30),
                widget.token,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.connected});
  final bool connected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: connected ? kGreen.withValues(alpha: 0.15) : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        connected ? S.connected : S.disconnected,
        style: TextStyle(
          color: connected ? kGreen : kMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
