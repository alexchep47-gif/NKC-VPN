import 'package:flutter/services.dart';

/// Ce que le téléphone sait de son accès à Internet, hors tunnel VPN.
enum NetworkReach {
  /// Un réseau Wi-Fi ou mobile validé par Android.
  online,

  /// Un réseau existe mais Android n’y trouve pas Internet (forfait épuisé,
  /// portail de connexion…).
  noInternet,

  /// Ni données mobiles ni Wi-Fi.
  offline,

  /// Inconnu (hors Android, canal indisponible).
  unknown,
}

class NetworkStatus {
  NetworkStatus._();

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');

  static Future<NetworkReach> check() async {
    try {
      final state = await _channel.invokeMethod<String>('networkState');
      return switch (state) {
        'online' => NetworkReach.online,
        'no_internet' => NetworkReach.noInternet,
        'offline' => NetworkReach.offline,
        _ => NetworkReach.unknown,
      };
    } catch (_) {
      return NetworkReach.unknown;
    }
  }

  /// Explication à montrer après un échec, ou null si le réseau n’y est pour rien.
  static String? explain(NetworkReach reach) => switch (reach) {
        NetworkReach.offline =>
          'Pas de connexion Internet : active tes données mobiles ou le Wi-Fi, puis réessaie.',
        NetworkReach.noInternet =>
          'Ton réseau n’a pas accès à Internet (forfait mobile épuisé ?). '
              'Recharge ton forfait ou connecte-toi au Wi-Fi, puis réessaie.',
        _ => null,
      };
}
