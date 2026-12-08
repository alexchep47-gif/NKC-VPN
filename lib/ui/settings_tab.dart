import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/admin_stats_service.dart';
import '../services/settings_store.dart';
import '../services/share_connection_service.dart';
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
      SnackBar(content: Text(S.tokenCopied)),
    );
  }

  Future<void> _inviteFriend() async {
    await Share.share(
      S.isEn
          ? 'Hi! Try NKC VPN — 1 GB FREE for 24h. My code: ${widget.token}. Channel: $kChannel'
          : 'Salut ! Teste NKC VPN, 1 Go GRATUIT 24h. Mon code : ${widget.token}. Chaîne : $kChannel',
    );
  }

  Future<void> _openHotspotSettings() async {
    final opened = await ShareConnectionService.instance.openHotspotSettings();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          opened ? S.hotspotSettingsOpened : S.hotspotSettingsUnavailable,
        ),
      ),
    );
  }

  Future<void> _openReferralDialog() async {
    final controller = TextEditingController(text: _store.sponsorCode ?? '');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.referFriend),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(S.referSubtitle),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: S.enterSponsorCode,
                hintText: S.sponsorCodeHint,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'share'),
            child: Text(S.inviteFriend),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(S.saveSponsorCode),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || action == null) return;
    if (action == 'share') {
      await _inviteFriend();
      return;
    }
    final saved = await _store.saveSponsorCode(action, ownToken: widget.token);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(saved ? S.sponsorCodeSaved : S.sponsorCodeInvalid)),
    );
  }

  Future<void> _claimReferralBonus() async {
    await _store.claimBonus();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.bonusClaimed)),
    );
  }

  Future<void> _openAdminGate() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.adminSpace),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: S.adminCode,
            border: const OutlineInputBorder(),
          ),
          obscureText: true,
          textCapitalization: TextCapitalization.characters,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.enter),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!AdminStatsService.isAdminCode(controller.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.accessDenied)),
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
                  trailing: _store.referralBonusReady
                      ? FilledButton(
                          onPressed: _claimReferralBonus,
                          child: Text(S.getBonus),
                        )
                      : _store.hasReferralBadge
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
                  onTap: _openReferralDialog,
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
                  leading: const Icon(Icons.wifi_tethering, color: kGreen),
                  title: Text(S.shareConnection),
                  subtitle: Text(S.hotspotOpenSettingsHint),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: _openHotspotSettings,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.speed, color: kGreen),
                  title: Text(S.highPerf),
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
                  title: Text(S.compress),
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
