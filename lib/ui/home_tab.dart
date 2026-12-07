import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../services/notification_service.dart';
import '../services/vpn_service.dart';
import 'account_page.dart';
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
    if (connected) {
      setState(() => connected = false);
      await NkcNotifications.instance.showVpnStopped();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tu es déconnecté.')),
      );
      return;
    }

    if (!hasActivePlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choisis un forfait pour démarrer.')),
      );
      return;
    }

    setState(() => _vpnActionInProgress = true);
    try {
      final permissionGranted = await _vpnService.requestPermission();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            permissionGranted
                ? 'Autorisation VPN accordée. Ton accès attend encore l’activation du service.'
                : 'Autorisation VPN refusée ou indisponible. Réessaie depuis Démarrer.',
          ),
        ),
      );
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
        actions: [
          IconButton(
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: kGreen.withValues(alpha: 0.2),
              child: const Icon(Icons.person, size: 18, color: kGreen),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: widget.token)),
            ),
          ),
        ],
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
                    style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasActivePlan ? '${remainingGb.toStringAsFixed(1)} Go' : '—',
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      color: titleColor,
                    ),
                  ),
                  if (hasActivePlan) ...[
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
                      expiresAt != null ? 'Expire le $expiresAt' : '',
                      style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Ouvre l\'onglet Forfaits pour recharger')),
                        );
                      },
                      child: const Text('Recharger'),
                    ),
                  ),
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
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Share.share(
                'Salut ! Teste NKC VPN avec 1 Go offert pendant 24 h. Mon code : ${widget.token}. Chaîne NKC VPN : $kChannel',
              ),
              icon: const Icon(Icons.share),
              label: const Text('Partager ma connexion'),
              style: OutlinedButton.styleFrom(
                foregroundColor: titleColor,
                side: BorderSide(color: titleColor),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: openChannel,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('Rejoindre la chaîne NKC VPN'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kGreen,
                side: const BorderSide(color: kGreen),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Forfaits populaires',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: titleColor),
          ),
          const SizedBox(height: 10),
          _FeaturedPlanCard(
            name: 'BEST SELLER 5 Go',
            price: '500 F',
            duration: '3 jours',
            badge: 'BEST SELLER',
            token: widget.token,
          ),
          _FeaturedPlanCard(
            name: '15 Go',
            price: '2 000 F',
            duration: '30 jours',
            token: widget.token,
          ),
          _FeaturedPlanCard(
            name: '30 Go',
            price: '3 800 F',
            duration: '30 jours',
            token: widget.token,
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        connected ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: connected ? kGreen : (isDark ? kMutedDark : kMuted),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        connected ? 'Connecté' : 'Déconnecté',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: titleColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    connected
                        ? 'Serveur automatique • Débit en direct'
                        : 'Connecte-toi pour activer le partage et voir ton débit.',
                    style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _vpnActionInProgress ? null : _toggleVpn,
                      style: FilledButton.styleFrom(
                        backgroundColor: connected ? Colors.red.shade600 : kGreen,
                      ),
                      child: _vpnActionInProgress
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(connected ? 'ARRÊTER' : 'DÉMARRER'),
                    ),
                  ),
                ],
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

class _FeaturedPlanCard extends StatelessWidget {
  const _FeaturedPlanCard({
    required this.name,
    required this.price,
    required this.duration,
    required this.token,
    this.badge,
  });

  final String name;
  final String price;
  final String duration;
  final String token;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Row(
          children: [
            Expanded(
              child: Text(name, style: TextStyle(fontWeight: FontWeight.w700, color: titleColor)),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: kGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge!,
                  style: const TextStyle(color: kGreen, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        subtitle: Text('$duration • $price', style: TextStyle(color: isDark ? kMutedDark : kMuted)),
        trailing: Icon(Icons.chevron_right, color: titleColor),
        onTap: () => showPlanConfirm(context, name, price, duration, token),
      ),
    );
  }
}
