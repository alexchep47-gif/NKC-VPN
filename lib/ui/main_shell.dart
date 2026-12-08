import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';
import '../services/admin_user_service.dart';
import '../services/nkc_api_client.dart';
import '../services/notification_service.dart';
import '../services/session_sync_service.dart';
import '../services/update_service.dart';
import '../services/wg_keypair_service.dart';
import 'forfaits_tab.dart';
import 'home_tab.dart';
import 'settings_tab.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  String? _token;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdates());
  }

  Future<void> _checkUpdates() async {
    final info = await UpdateService().check();
    if (!mounted || info == null || !info.isNewer) return;

    final prefs = await SharedPreferences.getInstance();
    final lastNotified = prefs.getString('nkc_update_notified');
    if (lastNotified != info.latestVersion) {
      await NkcNotifications.instance.showUpdateAvailable(info.latestVersion);
      await prefs.setString('nkc_update_notified', info.latestVersion);
    }

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.isEn ? 'Update available' : 'Mise à jour disponible'),
        content: Text(
          S.isEn
              ? 'Version ${info.latestVersion} is available (current: ${info.currentVersion}).'
              : 'La version ${info.latestVersion} est disponible (actuelle : ${info.currentVersion}).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(S.isEn ? 'Later' : 'Plus tard'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              UpdateService().openUpdate(info);
            },
            child: Text(S.isEn ? 'Update' : 'Mettre à jour'),
          ),
        ],
      ),
    );
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    var token = prefs.getString('nkc_token');
    if (token == null || token.isEmpty) {
      final rnd = Random.secure();
      const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
      final groups = List.generate(
        6,
        (_) => List.generate(
          4,
          (_) => alphabet[rnd.nextInt(alphabet.length)],
        ).join(),
      );
      token = 'NKC-${groups.join('-')}';
      await prefs.setString('nkc_token', token);
    }

    // 1) Keypair local (clé privée jamais uploadée)
    await WgKeypairService.instance.loadOrCreate();

    // 2) Register publicKey auprès de l’API
    final pub = WgKeypairService.instance.publicKey;
    if (pub != null && pub.isNotEmpty) {
      String? device;
      try {
        final info = await DeviceInfoPlugin().androidInfo;
        device = '${info.manufacturer} ${info.model}';
      } catch (_) {}
      await NkcApiClient.instance.register(
        token: token,
        publicKey: pub,
        appareil: device,
      );
    }

    // 3) Sync plan depuis /status
    await SessionSyncService.instance.sync(token);

    await AdminUserService.instance.ensureRegistered(token);
    if (mounted) {
      setState(() {
        _token = token;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(kLogoAsset, width: 128, height: 128, fit: BoxFit.contain),
              const SizedBox(height: 20),
              const CircularProgressIndicator(color: kGreen),
            ],
          ),
        ),
      );
    }

    final pages = [
      HomeTab(token: _token!),
      ForfaitsTab(token: _token!),
      SettingsTab(token: _token!),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home, color: kGreen),
            label: S.home,
          ),
          NavigationDestination(
            icon: const Icon(Icons.local_offer_outlined),
            selectedIcon: const Icon(Icons.local_offer, color: kGreen),
            label: S.plans,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings, color: kGreen),
            label: S.settings,
          ),
        ],
      ),
    );
  }
}
