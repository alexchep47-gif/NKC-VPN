import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'local_proxy_server.dart';
import 'settings_store.dart';
import 'vpn_service.dart';

/// Manages explicit HTTP and SOCKS proxies for clients on the Wi-Fi hotspot.
/// It does not forward arbitrary hotspot traffic or UDP.
class ShareConnectionService extends ChangeNotifier {
  ShareConnectionService._() {
    VpnService.instance.addListener(_onVpnStateChanged);
  }

  static final ShareConnectionService instance = ShareConnectionService._();
  static const int httpPort = 44355;
  static const int socksPort = 10808;
  static const MethodChannel _platform = MethodChannel('nkc.vpn/share');

  LocalProxyServer? _proxy;
  String? _lastErrorMessage;
  bool _starting = false;

  bool get isRunning => _proxy?.isRunning ?? false;
  String? get lastErrorMessage => _lastErrorMessage;

  /// Starts both listeners on the Wi-Fi interface, only while the VPN is up.
  Future<bool> setEnabled(bool enabled) async {
    if (!enabled) {
      final proxy = _proxy;
      _proxy = null;
      await proxy?.stop();
      await SettingsStore.instance.setShare(false);
      _lastErrorMessage = null;
      notifyListeners();
      return true;
    }
    if (!VpnService.instance.isConnected) {
      return _fail('Connecte le VPN avant d’activer le partage.');
    }
    if (isRunning) return true;
    if (_starting) return _fail('Le démarrage du proxy est déjà en cours.');

    _starting = true;
    LocalProxyServer? candidate;
    try {
      final host = await localIp();
      if (!VpnService.instance.isConnected) {
        return _fail('Le VPN s’est déconnecté avant le démarrage du proxy.');
      }
      if (host == null) {
        return _fail(
            'Aucune adresse Wi‑Fi trouvée. Active le point d’accès puis réessaie.');
      }
      final address = InternetAddress.tryParse(host);
      if (address == null || address.type != InternetAddressType.IPv4) {
        return _fail('Adresse IPv4 Wi‑Fi invalide : $host.');
      }

      candidate = LocalProxyServer(
        httpPort: httpPort,
        socksPort: socksPort,
        bindAddress: address,
      );
      _proxy = candidate;
      await candidate.start();
      if (_proxy != candidate ||
          !candidate.isRunning ||
          !VpnService.instance.isConnected) {
        if (_proxy == candidate) _proxy = null;
        await candidate.stop();
        await SettingsStore.instance.setShare(false);
        return _fail('Le VPN s’est déconnecté pendant le démarrage du proxy.');
      }

      await SettingsStore.instance.setShare(true);
      if (_proxy != candidate || !VpnService.instance.isConnected) {
        if (_proxy == candidate) _proxy = null;
        await candidate.stop();
        await SettingsStore.instance.setShare(false);
        return _fail('Le VPN s’est déconnecté pendant le démarrage du proxy.');
      }
      _lastErrorMessage = null;
      notifyListeners();
      return true;
    } on SocketException catch (error) {
      if (_proxy == candidate) _proxy = null;
      await candidate?.stop();
      await SettingsStore.instance.setShare(false);
      return _fail('Impossible d’ouvrir les ports proxy : ${error.message}');
    } catch (error) {
      if (_proxy == candidate) _proxy = null;
      await candidate?.stop();
      await SettingsStore.instance.setShare(false);
      return _fail('Démarrage du proxy impossible (${error.runtimeType}).');
    } finally {
      _starting = false;
    }
  }

  bool _fail(String message) {
    _lastErrorMessage = message;
    notifyListeners();
    return false;
  }

  void _onVpnStateChanged() {
    if (VpnService.instance.isConnected || _proxy == null) return;
    unawaited(_stopAfterVpnDisconnect());
  }

  Future<void> _stopAfterVpnDisconnect() async {
    final proxy = _proxy;
    _proxy = null;
    await proxy?.stop();
    await SettingsStore.instance.setShare(false);
    _lastErrorMessage = 'Le partage a été arrêté car le VPN est déconnecté.';
    notifyListeners();
  }

  /// Local Wi-Fi/hotspot IP, preferring access-point interfaces over Wi-Fi STA.
  Future<String?> localIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('softap') ||
            name.startsWith('ap') ||
            name.contains('swlan')) {
          for (final addr in iface.addresses) {
            if (!addr.isLoopback) return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('wlan') || name.contains('wifi')) {
          for (final addr in iface.addresses) {
            if (!addr.isLoopback) return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  String proxyGuide({required String host}) {
    return '''
NKC VPN — Partage

1) Connecte le VPN et active le point d’accès Wi‑Fi.
2) Sur l’autre appareil, rejoins ce Wi‑Fi.
3) Proxy HTTP/HTTPS : $host:$httpPort
4) Proxy SOCKS5 TCP : $host:$socksPort

Le proxy doit être configuré manuellement sur l’appareil client. Le relais ne prend pas en charge l’UDP ni le transfert transparent de tout le trafic du hotspot.
'''
        .trim();
  }

  Future<bool> openHotspotSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _platform.invokeMethod<bool>('openHotspotSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> copyProxyConfig(String host) async {
    await Clipboard.setData(
      ClipboardData(
          text: 'HTTP $host:$httpPort | SOCKS5 $host:$socksPort | NKC VPN'),
    );
  }
}
