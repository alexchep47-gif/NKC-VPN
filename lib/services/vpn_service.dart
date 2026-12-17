import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'network_status.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Pont Flutter vers la permission Android et le tunnel libXray natif.
///
/// Le tunnel vit dans un service Android : il continue quand on change d’écran
/// ou quand l’application est fermée. L’état affiché vient donc toujours de lui.
class VpnService extends ChangeNotifier {
  VpnService({bool? isAndroid}) : _isAndroid = isAndroid ?? Platform.isAndroid;

  static final VpnService instance = VpnService();

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');
  static const Duration _pollInterval = Duration(milliseconds: 250);

  /// Le natif teste le serveur puis Internet avant d’annoncer « connecté ».
  static const int _connectPolls = 360;

  final bool _isAndroid;
  VpnState _state = VpnState.disconnected;
  bool _busy = false;
  String? errorMessage;

  VpnState get state => _state;
  bool get isConnected => _state == VpnState.connected;

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }

  bool _fail(String? message) {
    errorMessage = message;
    _setState(VpnState.error);
    return false;
  }

  /// Aligne l’état affiché sur celui du service Android.
  Future<void> refreshState() async {
    if (!_isAndroid || _busy) return;
    try {
      final native = await _channel.invokeMethod<String>('tunnelState');
      if (_busy) return;
      _setState(switch (native) {
        'connected' => VpnState.connected,
        'connecting' => VpnState.connecting,
        'error' => VpnState.error,
        _ => VpnState.disconnected,
      });
    } on PlatformException {
      // L’état précédent reste affiché jusqu’à la prochaine lecture.
    } on MissingPluginException {
      // Même chose : le canal n’est pas encore prêt.
    }
  }

  Future<bool> requestPermission() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestVpnPermission') ?? false;
    } on PlatformException catch (e) {
      errorMessage = e.message?.isNotEmpty == true ? e.message : e.code;
      return false;
    } on MissingPluginException catch (e) {
      errorMessage = e.message ?? 'VPN permission channel unavailable';
      return false;
    }
  }

  Future<bool> connect(Map<String, dynamic> profile) async {
    if (!_isAndroid || _busy) return false;
    _busy = true;
    errorMessage = null;
    _setState(VpnState.connecting);
    try {
      if (!await requestPermission()) {
        return _fail(errorMessage ??
            'Autorisation VPN refusée. Accepte la demande Android pour te connecter.');
      }
      await _channel.invokeMethod<bool>('startTunnel', {'profile': profile});
      for (var attempt = 0; attempt < _connectPolls; attempt++) {
        await Future<void>.delayed(_pollInterval);
        final nativeState = await _channel.invokeMethod<String>('tunnelState');
        if (nativeState == 'connected') {
          _setState(VpnState.connected);
          return true;
        }
        if (nativeState == 'error') {
          final detail = await _channel.invokeMethod<String>('tunnelError');
          return _fail(await _networkExplanation() ??
              (detail?.trim().isNotEmpty == true
                  ? detail
                  : 'Xray tunnel failed without native error details'));
        }
        if (nativeState == 'disconnected') return _fail('Connexion annulée.');
      }
      await _channel.invokeMethod<bool>('stopTunnel');
      return _fail(await _networkExplanation() ??
          'Le serveur VPN met trop de temps à répondre. Réessaie.');
    } on PlatformException catch (e) {
      return _fail(e.message?.isNotEmpty == true ? e.message : e.code);
    } on MissingPluginException catch (e) {
      return _fail(e.message ?? 'VPN channel unavailable');
    } catch (e) {
      return _fail(e.toString());
    } finally {
      _busy = false;
    }
  }

  /// Après un échec : si le téléphone n’a pas Internet, c’est la vraie cause.
  Future<String?> _networkExplanation() async =>
      NetworkStatus.explain(await NetworkStatus.check());

  Future<void> disconnect() async {
    if (_isAndroid) {
      try {
        await _channel.invokeMethod<bool>('stopTunnel');
        for (var attempt = 0; attempt < 50; attempt++) {
          final nativeState = await _channel.invokeMethod<String>('tunnelState');
          if (nativeState == 'disconnected') break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      } on PlatformException {
        // Local UI state is cleared even if Android already stopped the service.
      } on MissingPluginException {
        // Local UI state is cleared even if Android already stopped the service.
      }
    }
    errorMessage = null;
    _setState(VpnState.disconnected);
  }

  /// Octets reçus et envoyés par l’application depuis le démarrage du téléphone.
  Future<({int received, int sent})?> trafficBytes() async {
    if (!_isAndroid) return null;
    try {
      final values = await _channel.invokeListMethod<int>('trafficBytes');
      if (values == null || values.length != 2 || values.any((v) => v < 0)) return null;
      return (received: values[0], sent: values[1]);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
