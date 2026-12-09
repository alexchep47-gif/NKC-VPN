import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import 'activation_api_client.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Contrôleur VPN partagé par toute l’application.
///
/// La configuration est liée au token actif et le tunnel est exécuté par le
/// backend WireGuard natif. L’application ne déclare la connexion active qu’une
/// fois qu’une requête traverse le tunnel et que le moteur rapporte un handshake.
class VpnService extends ChangeNotifier {
  VpnService._internal()
      : _apiClient = ActivationApiClient(
          baseUrl: AppConfig.runtime.apiBaseUrl,
          apiKey: AppConfig.runtime.apiKey,
        );

  factory VpnService() => instance;
  static final VpnService instance = VpnService._internal();

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');
  static const EventChannel _stageChannel = EventChannel('nkc.vpn/stages');

  final ActivationApiClient _apiClient;
  VpnState _state = VpnState.disconnected;
  String? _activeToken;

  VpnState get state => _state;
  bool get isConnected => _state == VpnState.connected;

  /// Stages from the same native GoBackend that owns the active tunnel.
  Stream<VpnState> get vpnStageSnapshot {
    if (!Platform.isAndroid) return const Stream<VpnState>.empty();
    return _stageChannel
        .receiveBroadcastStream()
        .map(stateForNativeStage)
        .where((state) => state != null)
        .cast<VpnState>();
  }

  static VpnState? stateForNativeStage(Object? stage) {
    switch (stage?.toString().toLowerCase()) {
      case 'connecting':
        return VpnState.connecting;
      case 'connected':
        return VpnState.connected;
      case 'disconnecting':
      case 'disconnected':
        return VpnState.disconnected;
      default:
        return null;
    }
  }

  void applyNativeStage(Object? stage) {
    final nextState = stateForNativeStage(stage);
    if (nextState != null) _setState(nextState);
  }

  Future<void> refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final running =
          await _channel.invokeMethod<bool>('isVpnServiceRunning') ?? false;
      if (!running) {
        _setState(VpnState.disconnected);
        return;
      }
      final handshake = await _channel.invokeMethod<int>(
            'latestWireGuardHandshakeEpochMillis',
          ) ??
          0;
      if (handshake > 0) {
        _setState(VpnState.connected);
      } else {
        // A running VpnService without any successful peer handshake is not a
        // usable connection; stop it instead of showing a false connected state.
        await _stopNativeTunnel();
        _setState(VpnState.disconnected);
      }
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

  Future<bool> connect({required String token}) async {
    if (_state == VpnState.connected || _state == VpnState.connecting) {
      return _state == VpnState.connected;
    }
    if (!Platform.isAndroid || token.trim().isEmpty) {
      _setState(VpnState.error);
      return false;
    }

    _setState(VpnState.connecting);
    var peerProvisioned = false;
    final normalizedToken = token.trim().toUpperCase();
    try {
      final permissionGranted = await requestPermission();
      if (!permissionGranted) {
        _setState(VpnState.disconnected);
        return false;
      }

      final publicKey =
          await _channel.invokeMethod<String>('getWireGuardPublicKey');
      if (publicKey == null || publicKey.isEmpty) {
        _setState(VpnState.error);
        return false;
      }

      final provision =
          await _apiClient.provisionPeer(normalizedToken, publicKey);
      if (!provision.isSuccess || provision.data == null) {
        _setState(VpnState.error);
        return false;
      }
      peerProvisioned = true;
      final wireguard = provision.data!['wireguard'];
      if (wireguard is! Map) {
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _setState(VpnState.error);
        return false;
      }

      final configuration = Map<String, dynamic>.from(wireguard);
      final started = await _channel.invokeMethod<bool>(
            'startWireGuardTunnel',
            configuration,
          ) ??
          false;
      if (!started) {
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _setState(VpnState.error);
        return false;
      }

      // This status call is deliberately made after tunnel startup. If it
      // succeeds, the API is reachable through the routed VPN connection.
      final tunnelProbe = await _apiClient.statusResult(normalizedToken);
      var handshake = 0;
      if (tunnelProbe.isSuccess) {
        for (var attempt = 0; attempt < 10 && handshake == 0; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          handshake = await _channel.invokeMethod<int>(
                'latestWireGuardHandshakeEpochMillis',
              ) ??
              0;
        }
      }
      if (!tunnelProbe.isSuccess || handshake <= 0) {
        await _stopNativeTunnel();
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _setState(VpnState.error);
        return false;
      }

      _activeToken = normalizedToken;
      _setState(VpnState.connected);
      return true;
    } on PlatformException {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _setState(VpnState.error);
      return false;
    } on MissingPluginException {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _setState(VpnState.error);
      return false;
    } catch (_) {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _setState(VpnState.error);
      return false;
    }
  }

  Future<void> disconnect({String? token}) async {
    await _stopNativeTunnel();

    final tokenToRemove = token?.trim().isNotEmpty == true
        ? token!.trim().toUpperCase()
        : _activeToken;
    if (tokenToRemove != null && tokenToRemove.isNotEmpty) {
      await _apiClient.removePeer(tokenToRemove);
    }
    _activeToken = null;
    _setState(VpnState.disconnected);
  }

  Future<void> _stopNativeTunnel() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopVpnService');
    } on PlatformException {
      // Android may already have stopped the service.
    } on MissingPluginException {
      // Tests and platforms without the native bridge.
    }
  }

  Future<void> _rollbackPeer(String token, bool provisioned) async {
    if (provisioned) await _apiClient.removePeer(token);
  }

  void markDisconnected() => _setState(VpnState.disconnected);

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }
}
