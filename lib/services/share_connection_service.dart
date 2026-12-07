import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Logique de partage de connexion (point d'accès + proxy local).
class ShareConnectionService {
  ShareConnectionService._();
  static final ShareConnectionService instance = ShareConnectionService._();

  static const int httpPort = 44355;
  static const int socksPort = 10808;

  /// IP locale Wi‑Fi / hotspot si disponible.
  Future<String?> localIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('wlan') ||
            name.contains('ap') ||
            name.contains('swlan') ||
            name.contains('wifi') ||
            name.contains('rmnet') == false) {
          for (final addr in iface.addresses) {
            if (!addr.isLoopback) return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return null;
  }

  String proxyGuide({required String host}) {
    return '''
NKC VPN — Partage

1) Active le point d’accès Wi‑Fi (nom suggéré : NKC VPN).
2) Sur l’autre appareil, rejoins ce Wi‑Fi.
3) Proxy HTTP : $host:$httpPort
4) SOCKS5 (jeux / apps) : $host:$socksPort

Android : Wi‑Fi > (i) > Proxy manuel
iPhone : Réglages > Wi‑Fi > (i) > Configurer le proxy > Manuel
''';
        .trim();
  }

  Future<void> openHotspotSettings() async {
    // Intent Android paramètres point d'accès.
    final uris = [
      Uri.parse('android.settings.TETHER_SETTINGS'),
      Uri.parse('android-app://com.android.settings'),
      Uri.parse('package:com.android.settings'),
    ];
    for (final u in uris) {
      try {
        if (await canLaunchUrl(u)) {
          await launchUrl(u, mode: LaunchMode.externalApplication);
          return;
        }
      } catch (_) {}
    }
    try {
      await launchUrl(
        Uri.parse('android.settings.SETTINGS'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  Future<void> copyProxyConfig(String host) async {
    final text =
        'HTTP $host:$httpPort | SOCKS5 $host:$socksPort | NKC VPN';
    await Clipboard.setData(ClipboardData(text: text));
  }
}
