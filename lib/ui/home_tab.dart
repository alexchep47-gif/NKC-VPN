import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../services/notification_service.dart';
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
  bool connected = false;
  double remainingGb = 0;
  double usedGb = 0;
  double totalGb = 0;
  String? expiresAt;
  bool hasActivePlan = false;
  bool _quotaNotified = false;
  bool _expiredNotified = false;
  final double _dl = 12;
  final double _ul = 4;
  final VpnService _vpnService = VpnService();
  bool _vpnActionInProgress = false;

  @override
  void initState() {
    super.initState();
    _loadPlanState();
  }

  Future<void> _loadPlanState() async {
    final prefs = await SharedPreferences.getInstance();
    final remaining = prefs.getDouble('nkc_remaining_gb') ?? 0;
    final used = prefs.getDouble('nkc_used_gb') ?? 0;
    final total = prefs.getDouble('nkc_total_gb') ?? (remaining + used);
    final exp = prefs.getString('nkc_expires_at');
    final active = prefs.getBool('nkc_has_plan') ?? false;
    if (!mounted) return;
    setState(() {
      remainingGb = remaining;
      usedGb = used;
      totalGb = total > 0 ? total : (remaining + used);
      expiresAt = exp;
      hasActivePlan = active;
    });
    await _evaluateQuotaNotifications();
  }

  Future<void> _evaluateQuotaNotifications() async {
    if (!hasActivePlan) return;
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

    // Réponse immédiate UI (0 ms d'attente visuelle)
    if (connected) {
      setState(() => connected = false);
      await NkcNotifications.instance.showVpnStopped();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Déconnecté.')),
      );
      return;
    }

    if (!hasActivePlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ton forfait est expiré ou absent. Choisis un forfait.'),
        ),
      );
      return;
    }

    setState(() {
      connected = true;
      _vpnActionInProgress = true;
    });
    await NkcNotifications.instance.showVpnStarted();

    try {
      final permissionGranted = await _vpnService.requestPermission();
      if (!mounted) return;
      if (!permissionGranted) {
        setState(() => connected = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sans VPN — navigation normale. Tu peux réessayer plus tard.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => connected = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Connexion échouée. Vérifie ton réseau, puis Réessayer.'),
          ),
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

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/branding/nkc-vpn-logo-original.png',
                width: 36,
                height: 36,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'NKC VPN',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: titleColor,
                fontSize: 20,
              ),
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
                    hasActivePlan ? 'Go restants' : 'Aucun forfait actif',
                    style: TextStyle(
                      color: isDark ? kMutedDark : kMuted,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasActivePlan ? '${remainingGb.toStringAsFixed(1)} Go' : '—',
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: titleColor,
                    ),
                  ),
                  if (hasActivePlan) ...[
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
                      expiresAt != null ? 'Expire le $expiresAt' : '',
                      style: TextStyle(
                        color: isDark ? kMutedDark : kMuted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          BandwidthWave(
            active: connected,
            downloadMbps: _dl,
            uploadMbps: _ul,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    connected ? 'Connecté' : 'Déconnecté',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    connected
                        ? 'Serveur auto • débit en direct'
                        : 'Appuie pour sécuriser ta connexion.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isDark ? kMutedDark : kMuted,
                      fontSize: 13,
                    ),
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
                        connected ? 'DÉCONNECTER' : 'CONNECTER',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Mis en avant',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      'BEST SELLER 5 Go',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: kGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'BEST SELLER',
                      style: TextStyle(
                        color: kGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              subtitle: Text(
                '3 jours • 500 F',
                style: TextStyle(color: isDark ? kMutedDark : kMuted),
              ),
              trailing: Icon(Icons.chevron_right, color: titleColor),
              onTap: () => showPlanConfirm(
                context,
                'BEST SELLER 5 Go',
                '500 F',
                '3 jours',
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
        color: connected
            ? kGreen.withValues(alpha: 0.15)
            : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        connected ? 'Connecté' : 'Déconnecté',
        style: TextStyle(
          color: connected ? kGreen : kMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
