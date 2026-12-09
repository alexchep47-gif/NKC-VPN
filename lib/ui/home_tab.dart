import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/bandwidth_monitor.dart';
import '../services/notification_service.dart';
import '../services/plan_sync_service.dart';
import '../services/vpn_service.dart';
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
  bool _syncInProgress = false;
  Timer? _planPoll;
  StreamSubscription<VpnState>? _vpnStageSubscription;

  bool get _isUnlimitedPlan {
    final n = (planName ?? '').toUpperCase();
    return n.contains('ILLIMIT') || n.contains('UNLIMIT') || remainingGb >= 500;
  }

  @override
  void initState() {
    super.initState();
    _vpnService.addListener(_onVpnStateChanged);
    _vpnStageSubscription = _vpnService.vpnStageSnapshot.listen(
      _vpnService.applyNativeStage,
      onError: (Object _) {},
    );
    if (_vpnService.isConnected) {
      BandwidthMonitor.instance.start();
    } else {
      BandwidthMonitor.instance.stop();
    }
    _vpnService.refresh();
    _loadPlanState();
    BandwidthMonitor.instance.addListener(_onBw);
    _planPoll =
        Timer.periodic(const Duration(seconds: 30), (_) => _loadPlanState());
  }

  void _onBw() {
    if (mounted) setState(() {});
  }

  void _onVpnStateChanged() {
    if (mounted) {
      final isConnected = _vpnService.isConnected;
      setState(() => connected = isConnected);
      if (isConnected) {
        BandwidthMonitor.instance.start();
      } else {
        BandwidthMonitor.instance.stop();
      }
    }
  }

  @override
  void dispose() {
    _planPoll?.cancel();
    _vpnService.removeListener(_onVpnStateChanged);
    _vpnStageSubscription?.cancel();
    BandwidthMonitor.instance.removeListener(_onBw);
    super.dispose();
  }

  Future<void> _loadPlanState() async {
    if (_syncInProgress) return;
    _syncInProgress = true;
    final prefs = await SharedPreferences.getInstance();
    final wasActive = prefs.getBool('nkc_has_plan') ?? false;
    await PlanSyncService.instance.refresh(widget.token);
    final refreshedPrefs = await SharedPreferences.getInstance();
    final remaining = refreshedPrefs.getDouble('nkc_remaining_gb') ?? 0;
    final used = refreshedPrefs.getDouble('nkc_used_gb') ?? 0;
    final total =
        refreshedPrefs.getDouble('nkc_total_gb') ?? (remaining + used);
    final exp = refreshedPrefs.getString('nkc_expires_at');
    final name = refreshedPrefs.getString('nkc_plan_name');
    final active = refreshedPrefs.getBool('nkc_has_plan') ?? false;
    final just = refreshedPrefs.getBool('nkc_plan_just_activated') ?? false;
    if (just) {
      await refreshedPrefs.setBool('nkc_plan_just_activated', false);
    }
    if (!mounted) {
      _syncInProgress = false;
      return;
    }
    setState(() {
      remainingGb = remaining;
      usedGb = used;
      totalGb = total > 0 ? total : (remaining + used);
      expiresAt = exp;
      planName = name;
      hasActivePlan = active;
    });
    if (!wasActive && active && name != null) {
      await NkcNotifications.instance.showPlanActivated(
        planName: name,
        gbLabel: S.formatGb(total),
      );
    }
    await _evaluateQuotaNotifications();
    _syncInProgress = false;
  }

  Future<void> _evaluateQuotaNotifications() async {
    if (!hasActivePlan || _isUnlimitedPlan) return;
    if (expiresAt != null) {
      try {
        final parsedIso = DateTime.tryParse(expiresAt!);
        final parts = expiresAt!.split('/');
        final d = parsedIso ??
            (parts.length >= 3
                ? DateTime(
                    int.parse(parts[2].split(' ').first),
                    int.parse(parts[1]),
                    int.parse(parts[0]),
                  )
                : null);
        if (d != null && d.isBefore(DateTime.now()) && !_expiredNotified) {
          _expiredNotified = true;
          await NkcNotifications.instance.showPlanExpired();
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
      await _vpnService.disconnect(token: widget.token);
      if (mounted) setState(() => connected = false);
      await NkcNotifications.instance.showVpnStopped();
      return;
    }

    if (!hasActivePlan) {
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

    setState(() => _vpnActionInProgress = true);

    try {
      final started = await _vpnService.connect(token: widget.token);
      if (started) {
        await NkcNotifications.instance.showVpnStarted();
      } else if (mounted) {
        setState(() => connected = false);
        final message = _vpnService.lastErrorMessage;
        if (message != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => connected = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Échec de connexion VPN (${error.runtimeType}).')),
        );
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
              child: Image.asset(kLogoAsset,
                  width: 36, height: 36, fit: BoxFit.cover),
            ),
            const SizedBox(width: 8),
            Text(
              'NKC VPN',
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: titleColor, fontSize: 20),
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
                    style: TextStyle(
                        color: isDark ? kMutedDark : kMuted, fontSize: 13),
                  ),
                  if (hasActivePlan && planName != null) ...[
                    const SizedBox(height: 4),
                    Text(planName!,
                        style: TextStyle(
                            fontWeight: FontWeight.w600, color: titleColor)),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    remainingLabel,
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: titleColor),
                  ),
                  if (hasActivePlan && !_isUnlimitedPlan) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: remainingGb /
                            (remainingGb + usedGb).clamp(0.01, 999),
                        minHeight: 8,
                        backgroundColor: Colors.grey.shade200,
                        color: kGreen,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      expiresAt != null ? '${S.expiresOn} $expiresAt' : '',
                      style: TextStyle(
                          color: isDark ? kMutedDark : kMuted, fontSize: 13),
                    ),
                  ],
                  if (hasActivePlan && _isUnlimitedPlan) ...[
                    const SizedBox(height: 8),
                    Text(
                      expiresAt != null ? '${S.expiresOn} $expiresAt' : '',
                      style: TextStyle(
                          color: isDark ? kMutedDark : kMuted, fontSize: 13),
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
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                        color: titleColor),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _vpnActionInProgress ? null : _toggleVpn,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            connected ? Colors.red.shade600 : kNightBlue,
                        minimumSize: const Size(double.infinity, 52),
                      ),
                      child: Text(
                        connected ? S.disconnect : S.connect,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  if (!connected && _vpnService.lastErrorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline, color: Colors.red),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_vpnService.lastErrorMessage!)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(S.featured,
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  color: titleColor)),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              title: Text('BEST SELLER 5 ${S.dataUnit}',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: titleColor)),
              subtitle: Text('${S.day(3)} • 500 F'),
              trailing: Icon(Icons.chevron_right, color: titleColor),
              onTap: () => showPlanConfirm(
                context,
                'BEST SELLER 5 ${S.dataUnit}',
                '500 F',
                S.day(3),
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
        color:
            connected ? kGreen.withValues(alpha: 0.15) : Colors.grey.shade200,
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
