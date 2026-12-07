import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../l10n/app_strings.dart';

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
    description: 'Connexion, quota, forfait et mises à jour',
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
            channelDescription: 'Connexion, quota, forfait et mises à jour',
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
        S.isEn ? 'NKC VPN is connected' : 'NKC VPN est connecté',
        S.isEn
            ? 'Your connection is protected. Enjoy your plan.'
            : 'Ta connexion est protégée. Profite de ton forfait.',
      );

  Future<void> showVpnStopped() => _show(
        2,
        S.isEn ? 'NKC VPN is disconnected' : 'NKC VPN est déconnecté',
        S.isEn
            ? 'The connection has been stopped.'
            : 'La connexion a été arrêtée.',
      );

  Future<void> showQuotaHalf() => _show(
        3,
        S.isEn
            ? 'Half of your plan is used'
            : 'La moitié de ton forfait est utilisée',
        S.isEn
            ? 'Consider topping up soon.'
            : 'Pense à recharger bientôt.',
      );

  Future<void> showPlanExpired() => _show(
        4,
        S.isEn ? 'Plan expired' : 'Forfait expiré',
        S.isEn
            ? 'Your NKC VPN plan has expired. Top up to continue.'
            : 'Ton forfait NKC VPN est expiré. Recharge pour continuer.',
      );

  Future<void> showUpdateAvailable(String version) => _show(
        5,
        S.isEn ? 'Update available' : 'Mise à jour disponible',
        S.isEn
            ? 'NKC VPN $version is ready.'
            : 'NKC VPN $version est prêt.',
      );

  Future<void> showPlanActivated({
    required String planName,
    required String gbLabel,
  }) =>
      _show(
        6,
        S.planActivatedTitle,
        S.planActivatedBody(planName, gbLabel),
      );
}
