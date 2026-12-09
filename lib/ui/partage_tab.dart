import 'dart:async';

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

class _PartageTabState extends State<PartageTab> with WidgetsBindingObserver {
  String? _ip;
  bool _loadingIp = false;
  bool _shareActionInProgress = false;
  final _share = ShareConnectionService.instance;
  final _store = SettingsStore.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _share.addListener(_onShareChanged);
    unawaited(_refreshIp());
    if (_store.shareOn && !_share.isRunning) {
      unawaited(_share.setEnabled(false));
    }
  }

  void _onShareChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshIp());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _share.removeListener(_onShareChanged);
    super.dispose();
  }

  Future<void> _refreshIp() async {
    if (mounted) setState(() => _loadingIp = true);
    final ip = await _share.localIp();
    if (!mounted) return;
    setState(() {
      _ip = ip;
      _loadingIp = false;
    });
  }

  Future<void> _toggleShare(bool on) async {
    if (_shareActionInProgress) return;
    setState(() => _shareActionInProgress = true);
    final enabled = await _share.setEnabled(on);
    if (!mounted) return;
    setState(() => _shareActionInProgress = false);
    if (!enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _share.lastErrorMessage ??
                (S.isEn
                    ? 'Could not start the proxy.'
                    : 'Impossible de démarrer le proxy.'),
          ),
        ),
      );
      return;
    }
    if (!on) return;

    await _refreshIp();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          S.isEn
              ? 'Proxy is running on the Wi‑Fi interface. Connect a hotspot client and configure its manual proxy.'
              : 'Le proxy fonctionne sur l’interface Wi‑Fi. Connecte un appareil au hotspot et configure son proxy manuel.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final host = _ip ?? '—';

    return Scaffold(
      appBar: AppBar(
        title: Text(S.share,
            style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => AccountPage(token: widget.token)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              title: Text(S.shareConnection,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: titleColor)),
              subtitle: Text(
                _share.isRunning
                    ? S.shareOnLabel
                    : (S.isEn
                        ? 'OFF — connect VPN to start'
                        : 'OFF — connecte le VPN pour démarrer'),
                style: TextStyle(color: isDark ? kMutedDark : kMuted),
              ),
              value: _share.isRunning,
              activeColor: kGreen,
              onChanged: _shareActionInProgress ? null : _toggleShare,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.shareWifiTitle,
                      style: TextStyle(
                          fontWeight: FontWeight.w800, color: titleColor)),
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
                  Text(
                      'HTTP/HTTPS (TCP) : $host:${ShareConnectionService.httpPort}'),
                  Text(
                      'SOCKS5 (TCP) : $host:${ShareConnectionService.socksPort}'),
                  const SizedBox(height: 8),
                  Text(
                    S.isEn
                        ? 'Manual proxy required. UDP and transparent forwarding of all hotspot traffic are not supported.'
                        : 'Proxy manuel obligatoire. L’UDP et le transfert transparent de tout le trafic hotspot ne sont pas pris en charge.',
                    style: TextStyle(
                        color: isDark ? kMutedDark : kMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: _refreshIp,
                        child: Text(S.isEn ? 'Refresh IP' : 'Actualiser IP'),
                      ),
                      FilledButton.tonal(
                        onPressed: _share.isRunning && _ip != null
                            ? () async {
                                final messenger = ScaffoldMessenger.of(context);
                                await _share.copyProxyConfig(_ip!);
                                if (!mounted) return;
                                messenger.showSnackBar(
                                  SnackBar(
                                      content: Text(S.isEn
                                          ? 'Proxy copied'
                                          : 'Proxy copié')),
                                );
                              }
                            : null,
                        child: Text(S.isEn ? 'Copy proxy' : 'Copier proxy'),
                      ),
                      FilledButton.tonal(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final opened = await _share.openHotspotSettings();
                          if (!opened && mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  S.isEn
                                      ? 'Open Android Settings > Hotspot manually.'
                                      : 'Ouvre manuellement Réglages Android > Point d’accès.',
                                ),
                              ),
                            );
                          }
                        },
                        child: Text(
                            S.isEn ? 'Hotspot settings' : 'Réglages hotspot'),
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
                ? 'Open Android hotspot settings, enable Wi‑Fi hotspot, then return here. Suggested name: NKC VPN.'
                : 'Ouvre les réglages hotspot Android, active le point d’accès Wi‑Fi puis reviens ici. Nom suggéré : NKC VPN.',
          ),
          _StepCard(
            n: 2,
            title: S.isEn ? 'Join the hotspot' : 'Rejoins le Wi‑Fi NKC VPN',
            body: S.isEn
                ? 'On the other device, connect to the hotspot, then set manual HTTP proxy host=$host port=${ShareConnectionService.httpPort}.'
                : 'Sur l’autre appareil : rejoins le hotspot puis règle le proxy HTTP manuel sur $host:${ShareConnectionService.httpPort}.',
          ),
          _StepCard(
            n: 3,
            title: S.isEn ? 'TCP proxy only' : 'Proxy TCP uniquement',
            body: S.isEn
                ? 'HTTP CONNECT for HTTPS and SOCKS5 CONNECT are supported. UDP and automatic routing of every app are not supported.'
                : 'HTTP CONNECT pour HTTPS et SOCKS5 CONNECT sont pris en charge. UDP et routage automatique de toutes les applis ne sont pas pris en charge.',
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
          child: Text('$n',
              style:
                  const TextStyle(color: kGreen, fontWeight: FontWeight.w800)),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(body),
      ),
    );
  }
}
