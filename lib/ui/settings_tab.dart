import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../services/admin_stats_service.dart';
import '../services/settings_store.dart';
import '../theme/theme_controller.dart';
import 'about_page.dart';
import 'admin_dashboard.dart';
import 'language_page.dart';
import 'recharge_history_page.dart';
import 'support_page.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.token});
  final String token;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  final _store = SettingsStore.instance;

  Future<void> _copyToken() async {
    await Clipboard.setData(ClipboardData(text: widget.token));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Token copié')),
    );
  }

  Future<void> _inviteFriend() async {
    await Share.share(
      'Salut ! Teste NKC VPN, 1 Go GRATUIT 24h. Mon code : ${widget.token}. '
      'Chaîne : $kChannel',
    );
    await _store.recordReferral();
    if (mounted) setState(() {});
    if (_store.hasReferralBadge && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Badge 1 Go : 5 parrainages atteints !')),
      );
    }
  }

  Future<void> _openAdminGate() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Espace administrateur'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Code admin',
            border: OutlineInputBorder(),
          ),
          obscureText: true,
          textCapitalization: TextCapitalization.characters,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Entrer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!AdminStatsService.isAdminCode(controller.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Accès refusé.')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AdminDashboardPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final muted = isDark ? kMutedDark : kMuted;
    final mode = ThemeController.instance.mode;
    final darkOn = mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Paramètres',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor, fontSize: 22),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionLabel('COMPTE'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.vpn_key_outlined, color: kGreen),
                  title: const Text('Mon Token'),
                  subtitle: Text(
                    widget.token,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  trailing: TextButton(
                    onPressed: _copyToken,
                    child: const Text('Copier'),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.history, color: kGreen),
                  title: const Text('Historique des recharges'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const RechargeHistoryPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.people_outline, color: kGreen),
                  title: const Text('Parrainer un ami'),
                  subtitle: const Text('Parraine 5 amis = 1 Go gratuit'),
                  trailing: _store.hasReferralBadge
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: kGreen.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            '1 Go',
                            style: TextStyle(
                              color: kGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        )
                      : Text(
                          '${_store.referralCount}/5',
                          style: TextStyle(color: muted, fontWeight: FontWeight.w600),
                        ),
                  onTap: _inviteFriend,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionLabel('CONNEXION'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.wifi_tethering, color: kGreen),
                  title: const Text('Partager ma connexion'),
                  subtitle: Text(
                    _store.shareOn
                        ? 'ON — Wi-Fi / HTTP 44355 / SOCKS 10808'
                        : 'OFF',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  value: _store.shareOn,
                  activeColor: kGreen,
                  onChanged: (v) async {
                    await _store.setShare(v);
                    setState(() {});
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.speed, color: kGreen),
                  title: const Text('Mode haute performance'),
                  value: _store.highPerf,
                  activeColor: kGreen,
                  onChanged: (v) async {
                    await _store.setHighPerf(v);
                    setState(() {});
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.compress, color: kGreen),
                  title: const Text('Compression des données'),
                  value: _store.dataCompress,
                  activeColor: kGreen,
                  onChanged: (v) async {
                    await _store.setCompress(v);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionLabel('APPARENCE'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    darkOn ? Icons.dark_mode : Icons.light_mode,
                    color: kGreen,
                  ),
                  title: const Text('Mode sombre'),
                  value: darkOn,
                  activeColor: kGreen,
                  onChanged: (v) async {
                    await ThemeController.instance.setMode(
                      v ? ThemeMode.dark : ThemeMode.light,
                    );
                    setState(() {});
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.language, color: kGreen),
                  title: const Text('Langue'),
                  subtitle: Text(
                    _store.language == 'en' ? 'English' : 'Français',
                    style: TextStyle(color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const LanguagePage()),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionLabel('AIDE'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.help_outline, color: kGreen),
                  title: const Text('Support'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SupportPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline, color: kGreen),
                  title: const Text('À propos NKC VPN'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AboutPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined, color: kNightBlue),
                  title: const Text('Admin'),
                  trailing: const Icon(Icons.lock_outline),
                  onTap: _openAdminGate,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: kMuted,
        ),
      ),
    );
  }
}
