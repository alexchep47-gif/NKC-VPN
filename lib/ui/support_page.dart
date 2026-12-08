import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.support,
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            S.supportIntro,
            style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.support_agent, color: kGreen),
                  title: Text(S.isEn ? 'Admin 1' : 'Admin 1'),
                  subtitle: Text('+$kAdmin1'),
                  trailing: const Icon(Icons.chat),
                  onTap: () => openWhatsApp(kAdmin1),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.support_agent, color: kGreen),
                  title: Text(S.isEn ? 'Admin 2' : 'Admin 2'),
                  subtitle: Text('+$kAdmin2'),
                  trailing: const Icon(Icons.chat),
                  onTap: () => openWhatsApp(kAdmin2),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.campaign_outlined, color: kGreen),
                  title: Text(S.whatsappChannel),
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
