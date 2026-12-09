import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/settings_store.dart';
import '../services/share_connection_service.dart';
import 'account_page.dart';

class PartageTab extends StatefulWidget {
  const PartageTab({super.key, required this.token});
  final String token;

  @override
  State<PartageTab> createState() => _PartageTabState();
}

class _PartageTabState extends State<PartageTab> {
  String? _ip;
  bool _loadingIp = false;
  final _share = ShareConnectionService.instance;
  final _store = SettingsStore.instance;

  @override
  void initState() {
    super.initState();
    _refreshIp();
  }

  Future<void> _refreshIp() async {
    setState(() => _loadingIp = true);
    final ip = await _share.localIp();
    if (!mounted) return;
    setState(() {
      _ip = ip;
      _loadingIp = false;
    });
  }

  Future<void> _toggleShare(bool on) async {
    await _store.setShare(on);
    setState(() {});
    if (on) {
      await _share.openHotspotSettings();
      await _refreshIp();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            S.isEn
                ? 'Enable the Wi‑Fi hotspot, then use the proxy ports below.'
                : 'Active le point d’accès Wi‑Fi, puis utilise les ports proxy ci‑dessous.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final host = _ip ?? '…';

    return Scaffold(
      appBar: AppBar(
        title: Text(S.share, style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: widget.token)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              title: Text(S.shareConnection, style: TextStyle(fontWeight: FontWeight.w700, color: titleColor)),
              subtitle: Text(
                _store.shareOn ? S.shareOnLabel : 'OFF',
                style: TextStyle(color: isDark ? kMutedDark : kMuted),
              ),
              value: _store.shareOn,
              activeColor: kGreen,
              onChanged: _toggleShare,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.shareWifiTitle, style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
                  const SizedBox(height: 8),
                  if (_loadingIp)
                    const LinearProgressIndicator()
                  else
                    Text(
                      S.isEn
                          ? 'This device IP: $host'
                          : 'IP de cet appareil : $host',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  const SizedBox(height: 8),
                  Text('HTTP : $host:${ShareConnectionService.httpPort}'),
                  Text('SOCKS5 : $host:${ShareConnectionService.socksPort}'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: _refreshIp,
                        child: Text(S.isEn ? 'Refresh IP' : 'Actualiser IP'),
                      ),
                      FilledButton.tonal(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          if (_ip != null) await _share.copyProxyConfig(_ip!);
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(content: Text(S.isEn ? 'Proxy copied' : 'Proxy copié')),
                          );
                        },
                        child: Text(S.isEn ? 'Copy proxy' : 'Copier proxy'),
                      ),
                      FilledButton.tonal(
                        onPressed: _share.openHotspotSettings,
                        child: Text(S.isEn ? 'Hotspot settings' : 'Réglages hotspot'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _StepCard(
            n: 1,
            title: S.isEn ? 'Turn on Wi‑Fi hotspot' : 'Active le partage Wi‑Fi',
            body: S.isEn
                ? 'Android settings > Hotspot > enable. Suggested name: NKC VPN.'
                : 'Réglages Android > Point d’accès Wi‑Fi > active-le. Nomme le réseau NKC VPN.',
          ),
          _StepCard(
            n: 2,
            title: S.isEn ? 'Join the hotspot' : 'Rejoins le Wi‑Fi NKC VPN',
            body: S.isEn
                ? 'On the other device, connect to the hotspot, then set manual proxy host=$host port=${ShareConnectionService.httpPort}.'
                : 'Sur l’autre appareil : Wi‑Fi > NKC VPN. Proxy manuel hôte=$host port=${ShareConnectionService.httpPort}.',
          ),
          _StepCard(
            n: 3,
            title: S.isEn ? 'Choose the port' : 'Choisis le type de connexion',
            body: S.isEn
                ? 'Browsing: HTTP ${ShareConnectionService.httpPort}. Games/apps: SOCKS ${ShareConnectionService.socksPort}.'
                : 'Navigation : port ${ShareConnectionService.httpPort}. Jeux / apps : port ${ShareConnectionService.socksPort}.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Share.share(
              S.isEn
                  ? 'Try NKC VPN — 1 GB free 24h. My code: ${widget.token}. Channel: $kChannel'
                  : 'Salut ! Teste NKC VPN avec 1 Go offert 24 h. Mon code : ${widget.token}. Chaîne : $kChannel',
            ),
            icon: const Icon(Icons.share),
            label: Text(S.inviteFriend),
          ),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.n, required this.title, required this.body});
  final int n;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: kGreen.withValues(alpha: 0.15),
          child: Text('$n', style: const TextStyle(color: kGreen, fontWeight: FontWeight.w800)),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(body),
      ),
    );
  }
}
