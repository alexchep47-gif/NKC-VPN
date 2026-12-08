import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/share_connection_service.dart';
import 'account_page.dart';

class PartageTab extends StatefulWidget {
  const PartageTab({super.key, required this.token});
  final String token;

  @override
  State<PartageTab> createState() => _PartageTabState();
}

class _PartageTabState extends State<PartageTab> {
  bool _openingSettings = false;
  final _share = ShareConnectionService.instance;

  Future<void> _openHotspotSettings() async {
    if (_openingSettings) return;
    setState(() => _openingSettings = true);
    final opened = await _share.openHotspotSettings();
    if (!mounted) return;
    setState(() => _openingSettings = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          opened ? S.hotspotSettingsOpened : S.hotspotSettingsUnavailable,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.share,
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
        actions: [
          IconButton(
            tooltip: S.account,
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => AccountPage(token: widget.token),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.wifi_tethering, size: 30, color: kGreen),
                  const SizedBox(height: 12),
                  Text(
                    S.shareConnection,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(S.hotspotInstructions),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _openingSettings ? null : _openHotspotSettings,
                      icon: _openingSettings
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.settings),
                      label: Text(S.hotspotAction),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(S.hotspotImportant),
              subtitle: Text(S.hotspotDisclaimer),
            ),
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
