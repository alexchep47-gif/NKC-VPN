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
                    'Les appareils rejoignent ton point d’accès Wi-Fi, puis utilisent le port adapté à leur usage.',
                    style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _StepCard(n: 1, title: 'Active le partage Wi-Fi', body: 'Réglages Android > Point d’accès Wi-Fi > active-le. Nomme le réseau NKC VPN.', active: step == 0),
          _StepCard(n: 2, title: 'Rejoins le Wi-Fi NKC VPN', body: 'Sur l’autre appareil : Wi-Fi > NKC VPN. Ouvre les réglages du réseau et choisis le réglage manuel avec l’adresse de ton téléphone et le port 44355.', active: step == 1),
          _StepCard(n: 3, title: 'Choisis le type de connexion', body: 'Navigation : port 44355. Jeux et applications : port 10808. Sur iPhone : Réglages > Wi-Fi > (i) > Proxy manuel.', active: step == 2),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Share.share(
              'Salut ! Teste NKC VPN avec 1 Go offert pendant 24 h. Mon code : ${widget.token}. Chaîne NKC VPN : $kChannel',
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
