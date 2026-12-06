import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import 'account_page.dart';

class PartageTab extends StatefulWidget {
  const PartageTab({super.key, required this.token});
  final String token;

  @override
  State<PartageTab> createState() => _PartageTabState();
}

class _PartageTabState extends State<PartageTab> {
  int step = 0;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    return Scaffold(
      appBar: AppBar(
        title: Text('Partage', style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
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
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Partager la connexion Wi-Fi', style: TextStyle(fontWeight: FontWeight.w800, color: titleColor, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(
                    'Les appareils rejoignent ton hotspot, puis utilisent le proxy HTTP 44355 ou SOCKS 10808.',
                    style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _StepCard(n: 1, title: 'Active le partage Wi-Fi', body: 'Parametres Android > Point d acces Wi-Fi > activer. Nomme le reseau NKC VPN.', active: step == 0),
          _StepCard(n: 2, title: 'Rejoins le Wi-Fi NKC VPN', body: 'Sur l autre appareil : Wi-Fi > NKC VPN. Appui long > Modifier > Proxy manuel : hote = IP de ton telephone, port 44355.', active: step == 1),
          _StepCard(n: 3, title: 'Proxy HTTP / SOCKS', body: 'HTTP : port 44355. SOCKS5 (jeux / apps) : port 10808. iPhone : Reglages > Wi-Fi > (i) > Proxy manuel.', active: step == 2),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Share.share(
              'Salut ! Teste NKC VPN, 1 Go GRATUIT 24h. Mon code : ${widget.token}. Chaine : $kChannel',
            ),
            icon: const Icon(Icons.share),
            label: const Text('Inviter un ami'),
          ),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.n, required this.title, required this.body, required this.active});
  final int n;
  final String title;
  final String body;
  final bool active;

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
