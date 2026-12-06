import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notifications locales NKC VPN.
class NkcNotifications {
  NkcNotifications._();
  static final NkcNotifications instance = NkcNotifications._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'nkc_vpn_status',
    'NKC VPN',
    description: 'Statut connexion, quota, forfait et mises a jour',
    importance: Importance.high,
  );

  Future<void> init() async {
    if (_ready) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _plugin.initialize(initSettings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_channel);
      await android?.requestNotificationsPermission();
      _ready = true;
    } catch (_) {
      // Tests / environnements sans plugin natif.
      _ready = false;
    }
  }

  Future<void> _show(int id, String title, String body) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.show(
        id,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'nkc_vpn_status',
            'NKC VPN',
            channelDescription: 'Statut connexion, quota, forfait et mises a jour',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> showVpnStarted() => _show(
        1,
        'NKC VPN connecte',
        'La connexion VPN est active. Profite de ton forfait en toute securite.',
      );

  Future<void> showVpnStopped() => _show(
        2,
        'NKC VPN deconnecte',
        'La connexion VPN a ete arretee.',
      );

  Future<void> showQuotaHalf() => _show(
        3,
        'Quota a 50 %',
        'Tu as utilise la moitie de ton forfait. Pense a recharger bientot.',
      );

  Future<void> showPlanExpired() => _show(
        4,
        'Forfait expire',
        'Ton forfait NKC VPN a expire. Recharge pour continuer a naviguer.',
      );

  Future<void> showUpdateAvailable(String version) => _show(
        5,
        'Mise a jour disponible',
        'NKC VPN $version est pret. Ouvre Compte > Verifier les mises a jour.',
      );
}
