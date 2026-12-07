import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../services/admin_user_service.dart';
import '../services/notification_service.dart';
import '../services/update_service.dart';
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
    _loadToken();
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
        title: const Text('Mise à jour disponible'),
        content: Text(
          'La version ${info.latestVersion} est disponible '
          '(actuelle : ${info.currentVersion}).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Plus tard')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              UpdateService().openUpdate(info);
            },
            child: const Text('Mettre à jour'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadToken() async {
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
    // Registre admin local (tokens visibles uniquement après code admin).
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
              Image.asset(
                kLogoAsset,
                width: 128,
                height: 128,
                fit: BoxFit.contain,
              ),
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
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: kGreen),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_offer_outlined),
            selectedIcon: Icon(Icons.local_offer, color: kGreen),
            label: 'Forfaits',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings, color: kGreen),
            label: 'Paramètres',
          ),
        ],
      ),
    );
  }
}
