import 'dart:io';

import 'package:flutter/services.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Abstraction VPN et demande d’autorisation native Android.
class VpnService {
  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');

  VpnState state = VpnState.disconnected;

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

  Future<void> connect() async {
    state = VpnState.error;
  }

  Future<void> disconnect() async {
    state = VpnState.disconnected;
  }
}
