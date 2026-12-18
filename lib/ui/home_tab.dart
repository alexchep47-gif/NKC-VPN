import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/bandwidth_monitor.dart';
import '../services/nkc_api_client.dart';
import '../services/notification_service.dart';
import '../services/settings_store.dart';
import '../services/vpn_route.dart';
import '../services/vpn_service.dart';
import 'bandwidth_wave.dart';
import 'plan_confirm.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.token});
  final String token;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with WidgetsBindingObserver {
  double remainingGb = 0;
  double usedGb = 0;
  double totalGb = 0;
  double? bandwidthMbps;
  double? currentMbps;
  bool throttled = false;
  String? expiresAt;
  String? planName;
  bool hasActivePlan = false;
  bool _quotaNotified = false;
  bool _apiOnline = false;
  bool _loadingEntitlement = false;
  String? _apiErrorMessage;
  final VpnService _vpnService = VpnService.instance;
  bool _vpnActionInProgress = false;
  String? _vpnStatusMessage;
  Timer? _planPoll;

  bool get connected => _vpnService.isConnected;

  bool get _isUnlimitedPlan {
    final n = (planName ?? '').toUpperCase();
    return n.contains('ILLIMIT') || n.contains('UNLIMIT') || remainingGb >= 500;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _vpnService.addListener(_onVpnChanged);
    BandwidthMonitor.instance.addListener(_onBw);
    // Le tunnel survit aux changements d’écran : on reprend son état réel.
    if (connected) BandwidthMonitor.instance.start();
    _refresh();
    _planPoll = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  Future<void> _refresh() async {
    await _vpnService.refreshState();
    await _loadPlanState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _onVpnChanged() {
    if (!mounted) return;
    if (connected) {
      BandwidthMonitor.instance.start();
    } else {
      BandwidthMonitor.instance.stop();
    }
    setState(() {});
  }

  void _onBw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _planPoll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _vpnService.removeListener(_onVpnChanged);
    BandwidthMonitor.instance.removeListener(_onBw);
    BandwidthMonitor.instance.stop();
    super.dispose();
  }

  Future<void> _loadPlanState() async {
    if (_loadingEntitlement) return;
    _loadingEntitlement = true;
    try {
      final response = await ClientSessionService.instance.refreshFor(widget.token);
      final raw = response['entitlement'];
      final entitlement = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
      final remaining = (entitlement['remainingGb'] as num?)?.toDouble() ?? 0;
      final used = (entitlement['usedGb'] as num?)?.toDouble() ?? 0;
      final total = (entitlement['totalGb'] as num?)?.toDouble() ?? (remaining + used);
      final expiration = DateTime.tryParse(entitlement['expiresAt'] as String? ?? '');
      final exp = expiration == null
          ? null
          : '${expiration.day.toString().padLeft(2, '0')}/${expiration.month.toString().padLeft(2, '0')}/${expiration.year}';
      final name = entitlement['planName'] as String?;
      final speed = (entitlement['bandwidthMbps'] as num?)?.toDouble();
      final current = (entitlement['currentMbps'] as num?)?.toDouble();
      final slowed = entitlement['status'] == 'throttled';
      final active = entitlement['status'] == 'active' || slowed;
      if (!mounted) return;
      final wasActive = hasActivePlan;
      setState(() {
        _apiOnline = true;
        _apiErrorMessage = null;
        remainingGb = remaining;
        usedGb = used;
        totalGb = total;
        bandwidthMbps = speed;
        currentMbps = current;
        throttled = slowed;
        expiresAt = exp;
        planName = name;
        hasActivePlan = active;
      });
      if (!active && connected) {
        // Le serveur a fermé l’accès : ne pas laisser un tunnel sans Internet.
        await _vpnService.disconnect();
      }
      if (wasActive && !active) {
        await NkcNotifications.instance.showPlanExpired();
      }
      await _evaluateQuotaNotifications();
    } on NkcApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _apiOnline = false;
        _apiErrorMessage = error.message;
        // Une coupure réseau ne dit rien du forfait : on garde le dernier état connu.
        if (const {401, 403, 404, 409, 410}.contains(error.statusCode)) {
          hasActivePlan = false;
        }
      });
    } finally {
      _loadingEntitlement = false;
    }
  }

  Future<void> _evaluateQuotaNotifications() async {
    if (!hasActivePlan || _isUnlimitedPlan) return;
    final tot = totalGb <= 0 ? (remainingGb + usedGb) : totalGb;
    if (tot > 0 && usedGb / tot >= 0.5 && !_quotaNotified) {
      _quotaNotified = true;
      await NkcNotifications.instance.showQuotaHalf();
    }
  }

  Future<void> _toggleVpn() async {
    if (_vpnActionInProgress) return;

    if (connected) {
      setState(() => _vpnActionInProgress = true);
      await _vpnService.disconnect();
      if (mounted) setState(() => _vpnStatusMessage = null);
      await NkcNotifications.instance.showVpnStopped();
      if (mounted) setState(() => _vpnActionInProgress = false);
      return;
    }

    if (!hasActivePlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !_apiOnline && _apiErrorMessage != null
                ? _apiErrorMessage!
                : (S.isEn
                    ? 'No active plan. Choose a plan first.'
                    : 'Ton forfait est expiré ou absent. Choisis un forfait.'),
          ),
        ),
      );
      return;
    }

    setState(() {
      _vpnActionInProgress = true;
      _vpnStatusMessage = null;
    });
    try {
      final response = await ClientSessionService.instance.profileFor(widget.token);
      final rawProfile = response['profile'];
      if (rawProfile is! Map<String, dynamic>) {
        throw const NkcApiException(502, 'Profil Xray invalide.');
      }
      final store = SettingsStore.instance;
      final candidates = candidateProfiles(
        rawProfile,
        VpnRoute.parse(store.vpnRoute),
        lastWorking: store.lastWorkingRoute,
      );
      var started = false;
      for (final candidate in candidates) {
        if (!mounted) return;
        if (candidates.length > 1) {
          setState(() => _vpnStatusMessage = S.isEn
              ? 'Trying ${VpnRoute.parse(candidate.id).label(true)}…'
              : 'Essai : ${VpnRoute.parse(candidate.id).label(false)}…');
        }
        started = await _vpnService.connect(candidate.profile);
        if (started) {
          await store.setLastWorkingRoute(candidate.id);
          if (mounted) setState(() => _vpnStatusMessage = null);
          break;
        }
      }
      if (!started) {
        final detail = _vpnService.errorMessage;
        throw NkcApiException(
          0,
          detail != null && detail.trim().isNotEmpty
              ? detail
              : 'Le tunnel Xray n’a pas pu démarrer.',
        );
      }
      await NkcNotifications.instance.showVpnStarted();
    } on NkcApiException catch (error) {
      if (mounted) {
        setState(() => _vpnStatusMessage = error.message);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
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
          if (!_apiOnline)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _apiErrorMessage ?? (S.isEn
                    ? 'NKC server unavailable. Connect to the internet to refresh your plan.'
                    : 'Serveur NKC injoignable. Connecte-toi à Internet pour actualiser ton forfait.'),
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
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
                      S.isEn
                          ? '${S.formatGb(usedGb)} used of ${S.formatGb(totalGb > 0 ? totalGb : remainingGb + usedGb)}'
                          : '${S.formatGb(usedGb)} utilisés sur ${S.formatGb(totalGb > 0 ? totalGb : remainingGb + usedGb)}',
                      style: TextStyle(color: titleColor, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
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
                  if (hasActivePlan && throttled) ...[
                    const SizedBox(height: 8),
                    Text(
                      S.isEn
                          ? 'Data used up: speed reduced to ${S.formatMbps(currentMbps ?? 1)} until your plan is renewed.'
                          : 'Données épuisées : vitesse réduite à ${S.formatMbps(currentMbps ?? 1)} jusqu’au renouvellement du forfait.',
                      style: const TextStyle(color: Colors.orange, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ] else if (hasActivePlan && bandwidthMbps != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      S.isEn
                          ? 'Max speed: ${S.formatMbps(bandwidthMbps!)}'
                          : 'Débit max : ${S.formatMbps(bandwidthMbps!)}',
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
                    connected
                        ? S.connected
                        : _vpnActionInProgress
                            ? (_vpnStatusMessage ?? S.connecting)
                            : (_vpnStatusMessage ?? S.disconnected),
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
              title: Text('BEST SELLER 5 ${S.dataUnit}', style: TextStyle(fontWeight: FontWeight.w700, color: titleColor)),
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
