import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/settings_store.dart';
import '../services/share_connection_service.dart';
import '../services/vpn_route.dart';
import '../theme/theme_controller.dart';
import 'about_page.dart';
import 'admin_login_dialog.dart';
import 'admin_dashboard.dart';
import 'language_page.dart';
import 'partage_tab.dart';
import 'recharge_history_page.dart';
import 'referral_page.dart';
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
      SnackBar(content: Text(S.tokenCopied)),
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

  Future<void> _chooseRoute() async {
    final chosen = await showModalBottomSheet<VpnRoute>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                S.isEn
                    ? 'If the VPN does not connect on your SIM, choose your operator.'
                    : 'Si le VPN ne se connecte pas avec ta SIM, choisis ton opérateur.',
              ),
            ),
            for (final route in VpnRoute.values)
              ListTile(
                key: Key('vpn-route-${route.id}'),
                leading: Icon(
                  route.id == _store.vpnRoute ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: kGreen,
                ),
                title: Text(route.label(S.isEn)),
                subtitle: Text(route.description(S.isEn)),
                onTap: () => Navigator.of(sheetContext).pop(route),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await _store.setVpnRoute(chosen.id);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(S.isEn
          ? 'Used at the next connection: ${chosen.label(true)}'
          : 'Utilisé à la prochaine connexion : ${chosen.label(false)}'),
    ));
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
          S.settings,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: titleColor,
            fontSize: 22,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionLabel(S.account),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.vpn_key_outlined, color: kGreen),
                  title: Text(S.myToken),
                  subtitle: Text(
                    widget.token,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  trailing: TextButton(
                    onPressed: _copyToken,
                    child: Text(S.copy),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.history, color: kGreen),
                  title: Text(S.rechargeHistory),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const RechargeHistoryPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.people_outline, color: kGreen),
                  title: Text(S.referFriend),
                  subtitle: Text(S.referSubtitle),
                  trailing: _store.hasReferralBadge
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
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
                          style: TextStyle(
                            color: muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ReferralPage()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionLabel(S.connection),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('vpn-route'),
                  leading: const Icon(Icons.alt_route, color: kGreen),
                  title: Text(S.isEn ? 'Network access' : 'Voie d’accès'),
                  subtitle: Text(
                    '${VpnRoute.parse(_store.vpnRoute).label(S.isEn)} · '
                    '${VpnRoute.parse(_store.vpnRoute).description(S.isEn)}',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _chooseRoute,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.wifi_tethering, color: kGreen),
                  title: Text(S.shareConnection),
                  subtitle: Text(
                    ShareConnectionService.instance.isRunning ? S.shareOnLabel : 'OFF',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => PartageTab(token: widget.token)),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionLabel(S.appearance),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    darkOn ? Icons.dark_mode : Icons.light_mode,
                    color: kGreen,
                  ),
                  title: Text(S.darkMode),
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
                  title: Text(S.language),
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
          _SectionLabel(S.help),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.help_outline, color: kGreen),
                  title: Text(S.support),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SupportPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline, color: kGreen),
                  title: Text(S.about),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AboutPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.admin_panel_settings_outlined,
                    color: kNightBlue,
                  ),
                  title: Text(S.admin),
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
