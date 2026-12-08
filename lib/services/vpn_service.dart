import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Contrôleur VPN partagé par toute l’application.
///
/// L’état et le processus vivent côté Android : la destruction d’un onglet
/// Flutter ne doit jamais arrêter le service natif.
class VpnService extends ChangeNotifier {
  VpnService._internal();
  factory VpnService() => instance;
  static final VpnService instance = VpnService._internal();

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');

  VpnState _state = VpnState.disconnected;
  VpnState get state => _state;
  bool get isConnected => _state == VpnState.connected;

  Future<void> refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final running = await _channel.invokeMethod<bool>('isVpnServiceRunning') ?? false;
      _setState(running ? VpnState.connected : VpnState.disconnected);
    } on PlatformException {
      // L’état local reste inchangé si Android ne répond pas encore.
    } on MissingPluginException {
      // Tests et plateformes non Android.
    }
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestVpnPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> connect() async {
    if (_state == VpnState.connected || _state == VpnState.connecting) {
      return _state == VpnState.connected;
    }
    _setState(VpnState.connecting);
    try {
      final permissionGranted = await requestPermission();
      if (!permissionGranted) {
        _setState(VpnState.disconnected);
        return false;
      }
      if (!Platform.isAndroid) {
        _setState(VpnState.error);
        return false;
      }
      final started = await _channel.invokeMethod<bool>('startVpnService') ?? false;
      _setState(started ? VpnState.connected : VpnState.error);
      return started;
    } on PlatformException {
      _setState(VpnState.error);
      return false;
    } on MissingPluginException {
      _setState(VpnState.error);
      return false;
    }
  }

  Future<void> disconnect() async {
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod<void>('stopVpnService');
      }
    } on PlatformException {
      // L’état Flutter reste cohérent même si Android est déjà arrêté.
    } on MissingPluginException {
      // Tests et plateformes non Android.
    }
    _setState(VpnState.disconnected);
  }

  void markDisconnected() => _setState(VpnState.disconnected);

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }
}
