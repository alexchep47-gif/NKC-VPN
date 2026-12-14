import 'dart:io';

import 'package:flutter/services.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Pont Flutter vers la permission Android et le tunnel libXray natif.
class VpnService {
  VpnService({bool? isAndroid}) : _isAndroid = isAndroid ?? Platform.isAndroid;

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');

  final bool _isAndroid;
  VpnState state = VpnState.disconnected;
  String? errorMessage;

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
    if (!_isAndroid) return false;
    state = VpnState.connecting;
    errorMessage = null;
    final permitted = await requestPermission();
    if (!permitted) {
      state = VpnState.error;
      errorMessage ??= 'VPN permission was not granted';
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
          errorMessage = await _channel.invokeMethod<String>('tunnelError');
          if (errorMessage?.trim().isNotEmpty != true) {
            errorMessage = 'Xray tunnel failed without native error details';
          }
          state = VpnState.error;
          return false;
        }
      }
      state = VpnState.error;
      errorMessage = 'Xray tunnel did not connect before timeout';
      return false;
    } on PlatformException catch (e) {
      errorMessage = e.message?.isNotEmpty == true ? e.message : e.code;
      state = VpnState.error;
      return false;
    } on MissingPluginException catch (e) {
      errorMessage = e.message ?? 'VPN channel unavailable';
      state = VpnState.error;
      return false;
    } catch (e) {
      errorMessage = e.toString();
      state = VpnState.error;
      return false;
    }
  }

  Future<void> disconnect() async {
    if (!_isAndroid) {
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
    errorMessage = null;
  }
}
