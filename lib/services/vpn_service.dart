import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Contrôleur VPN partagé — état côté Android (service foreground).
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
      final running =
          await _channel.invokeMethod<bool>('isVpnServiceRunning') ?? false;
      _setState(running ? VpnState.connected : VpnState.disconnected);
    } on PlatformException {
      _setState(VpnState.error);
    } on MissingPluginException {
      _setState(VpnState.error);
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

  /// [wgConfig] = fichier conf WireGuard complet (clé privée locale incluse).
  Future<bool> connect({String? wgConfig}) async {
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
      final started = await _channel.invokeMethod<bool>(
            'startVpnService',
            {'config': wgConfig ?? ''},
          ) ??
          false;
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

  Future<bool> disconnect() async {
    if (!Platform.isAndroid) {
      _setState(VpnState.disconnected);
      return true;
    }
    try {
      await _channel.invokeMethod<void>('stopVpnService');
      _setState(VpnState.disconnected);
      return true;
    } on PlatformException {
      _setState(VpnState.error);
      return false;
    } on MissingPluginException {
      _setState(VpnState.error);
      return false;
    }
  }

  void markDisconnected() => _setState(VpnState.disconnected);

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }
}
