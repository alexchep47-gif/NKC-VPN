import 'dart:io';

import 'package:flutter/services.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Pont Flutter vers la permission Android et le tunnel libXray natif.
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

  Future<bool> connect(Map<String, dynamic> profile) async {
    if (!Platform.isAndroid) return false;
    state = VpnState.connecting;
    final permitted = await requestPermission();
    if (!permitted) {
      state = VpnState.error;
      return false;
    }
    try {
      await _channel.invokeMethod<bool>('startTunnel', {'profile': profile});
      for (var attempt = 0; attempt < 100; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final nativeState = await _channel.invokeMethod<String>('tunnelState');
        if (nativeState == 'connected') {
          state = VpnState.connected;
          return true;
        }
        if (nativeState == 'error') {
          state = VpnState.error;
          return false;
        }
      }
      state = VpnState.error;
      return false;
    } on PlatformException {
      state = VpnState.error;
      return false;
    } on MissingPluginException {
      state = VpnState.error;
      return false;
    } catch (_) {
      state = VpnState.error;
      return false;
    }
  }

  Future<void> disconnect() async {
    if (!Platform.isAndroid) {
      state = VpnState.disconnected;
      return;
    }
    try {
      await _channel.invokeMethod<bool>('stopTunnel');
      for (var attempt = 0; attempt < 20; attempt++) {
        final nativeState = await _channel.invokeMethod<String>('tunnelState');
        if (nativeState == 'disconnected') break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } on PlatformException {
      // Local UI state is cleared even if Android already stopped the service.
    } on MissingPluginException {
      // Local UI state is cleared even if Android already stopped the service.
    }
    state = VpnState.disconnected;
  }
}
