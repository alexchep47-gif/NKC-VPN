import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/nkc_api_client.dart';
import '../services/update_service.dart';
import 'update_dialog.dart';
import '../theme/theme_controller.dart';
import 'admin_login_dialog.dart';
import 'admin_dashboard.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.token});
  final String token;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool _checkingUpdate = false;

  Future<void> _checkUpdateManual() async {
    setState(() => _checkingUpdate = true);
    final info = await UpdateService().check();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de vérifier les mises à jour pour le moment.')),
      );
      return;
    }
    if (!info.isNewer) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tu as déjà la dernière version (${info.currentVersion}).')),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mise à jour disponible'),
        content: Text('La version ${info.latestVersion} est disponible.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Plus tard')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              showUpdateDialog(context, info);
            },
            child: const Text('Télécharger'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAdminGate() async {
    final ok = await showAdminLoginDialog(context);
    if (!ok || !mounted) return;
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AdminDashboardPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final mode = ThemeController.instance.mode;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Compte', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 48,
                    backgroundColor: kGreen.withValues(alpha: 0.15),
                    child: const Icon(Icons.person, size: 48, color: kGreen),
                  ),
                  const SizedBox(height: 16),
                  Text('Token permanent',
                      style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.token,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: widget.token));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Token copié')),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(isDark ? Icons.dark_mode : Icons.light_mode, color: kGreen),
                  title: const Text('Mode sombre'),
                  subtitle: Text(
                    mode == ThemeMode.system
                        ? 'Automatique'
                        : (mode == ThemeMode.dark ? 'Sombre' : 'Clair'),
                  ),
                  value: mode == ThemeMode.dark ||
                      (mode == ThemeMode.system &&
                          MediaQuery.platformBrightnessOf(context) == Brightness.dark),
                  onChanged: (v) {
                    ThemeController.instance.setMode(v ? ThemeMode.dark : ThemeMode.light);
                    setState(() {});
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.system_update, color: kGreen),
                  title: const Text('Vérifier les mises à jour'),
                  subtitle: const Text('Recevoir les nouvelles versions'),
                  trailing: _checkingUpdate
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: _checkingUpdate ? null : _checkUpdateManual,
                ),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings, color: kNightBlue),
                  title: const Text('Tableau de bord Admin'),
                  subtitle: const Text('Uniquement Admin 1 et Admin 2'),
                  trailing: const Icon(Icons.lock_outline),
                  onTap: _openAdminGate,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.campaign_outlined, color: kGreen),
            title: const Text('Rejoindre la chaîne'),
            onTap: openChannel,
          ),
          ListTile(
            leading: const Icon(Icons.support_agent, color: kGreen),
            title: const Text('Contacter Admin 1'),
            subtitle: Text('+$kAdmin1'),
            onTap: () => openWhatsApp(kAdmin1),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent, color: kGreen),
            title: const Text('Contacter Admin 2'),
            subtitle: Text('+$kAdmin2'),
            onTap: () => openWhatsApp(kAdmin2),
          ),
          ListTile(
            leading: const Icon(Icons.people_outline, color: kGreen),
            title: const Text('Parrainer un ami'),
            subtitle: const Text('Ramène 5 amis qui paient : 1 Go offert, une seule fois'),
            onTap: () {
              Share.share(
                S.invitation(
                  referralCode: ClientSessionService.instance.referralCode,
                  channel: kChannel,
                ),
              );
            },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Ton historique et tes parrainages apparaîtront ici après leur activation.',
              style: TextStyle(color: isDark ? kMutedDark : kMuted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
