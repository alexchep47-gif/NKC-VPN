import 'package:material_ui/material_ui.dart';

import '../constants.dart';

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text('Support', style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Une question ou un problème ? Contacte un admin WhatsApp.',
            style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.support_agent, color: kGreen),
                  title: const Text('Admin 1'),
                  subtitle: Text('+$kAdmin1'),
                  trailing: const Icon(Icons.chat),
                  onTap: () => openWhatsApp(kAdmin1),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.support_agent, color: kGreen),
                  title: const Text('Admin 2'),
                  subtitle: Text('+$kAdmin2'),
                  trailing: const Icon(Icons.chat),
                  onTap: () => openWhatsApp(kAdmin2),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.campaign_outlined, color: kGreen),
                  title: const Text('Chaîne WhatsApp NKC VPN'),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: openChannel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
