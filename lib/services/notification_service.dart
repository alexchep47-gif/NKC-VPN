import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notifications locales NKC VPN (démarrage, quota 50 %, forfait expiré).
class NkcNotifications {
  NkcNotifications._();
  static final NkcNotifications instance = NkcNotifications._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'nkc_vpn_status',
    'NKC VPN',
    description: 'Statut connexion, quota et forfait',
    importance: Importance.high,
  );

  Future<void> init() async {
    if (_ready) return;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(initSettings);
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_channel);
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  Future<void> showVpnStarted() async {
    await init();
    await _plugin.show(
      1,
      'NKC VPN connecté',
      'La connexion VPN est active. Profite de ton forfait en toute sécurité.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'nkc_vpn_status',
          'NKC VPN',
          channelDescription: 'Statut connexion, quota et forfait',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
  }

  Future<void> showVpnStopped() async {
    await init();
    await _plugin.show(
      2,
      'NKC VPN déconnecté',
      'La connexion VPN a été arrêtée.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'nkc_vpn_status',
          'NKC VPN',
          channelDescription: 'Statut connexion, quota et forfait',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
  }

  Future<void> showQuotaHalf() async {
    await init();
    await _plugin.show(
      3,
      'Quota à 50 %',
      'Tu as utilisé la moitié de ton forfait. Pense à recharger bientôt.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'nkc_vpn_status',
          'NKC VPN',
          channelDescription: 'Statut connexion, quota et forfait',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
  }

  Future<void> showPlanExpired() async {
    await init();
    await _plugin.show(
      4,
      'Forfait expiré',
      'Ton forfait NKC VPN a expiré. Recharge pour continuer à naviguer.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'nkc_vpn_status',
          'NKC VPN',
          channelDescription: 'Statut connexion, quota et forfait',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
  }
}
