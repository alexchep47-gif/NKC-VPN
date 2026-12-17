import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/update_service.dart';
import 'update_dialog.dart';
import 'legal_pages.dart';
import 'support_page.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '…';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (_) {
      if (mounted) setState(() => _version = '2.5.5');
    }
  }

  Future<void> _checkUpdates() async {
    setState(() => _checking = true);
    final info = await UpdateService().check();
    if (!mounted) return;
    setState(() => _checking = false);
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            S.isEn
                ? 'Could not check for updates.'
                : 'Impossible de vérifier les mises à jour.',
          ),
        ),
      );
      return;
    }
    if (!info.isNewer) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            S.isEn
                ? 'You are up to date (v${info.currentVersion}).'
                : 'Tu es à jour (v${info.currentVersion}).',
          ),
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.isEn ? 'Update available' : 'Mise à jour disponible'),
        content: Text(
          S.isEn
              ? 'Version ${info.latestVersion} is available.'
              : 'Version ${info.latestVersion} disponible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(S.isEn ? 'Later' : 'Plus tard'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              showUpdateDialog(context, info);
            },
            child: Text(S.isEn ? 'Download' : 'Télécharger'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final muted = isDark ? kMutedDark : kMuted;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.isEn ? 'About' : 'À propos',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 12),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                kLogoAsset,
                width: 96,
                height: 96,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'NKC VPN',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            S.slogan,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: muted),
          ),
          const SizedBox(height: 4),
          Text(
            'v$_version',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 24),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.groups_outlined, color: kGreen),
                  title: Text(S.developedBy),
                  subtitle: const Text('NKC Team'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.support_agent, color: kGreen),
                  title: Text(S.contactUs),
                  subtitle: Text(S.support),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SupportPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined, color: kGreen),
                  title: Text(S.terms),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const TermsPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined, color: kGreen),
                  title: Text(S.privacy),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const PrivacyPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.system_update, color: kGreen),
                  title: Text(S.checkUpdates),
                  trailing: _checking
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: _checking ? null : _checkUpdates,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            S.isEn
                ? '© 2026 NKC VPN — All rights reserved'
                : '© 2026 NKC VPN — Tous droits réservés',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    );
  }
}
