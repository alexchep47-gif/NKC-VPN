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
  String? _lastErrorMessage;

  VpnState get state => _state;
  bool get isConnected => _state == VpnState.connected;
  String? get lastErrorMessage => _lastErrorMessage;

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
    _lastErrorMessage = null;
    if (_state == VpnState.connected || _state == VpnState.connecting) {
      return _state == VpnState.connected;
    }
    if (!Platform.isAndroid || token.trim().isEmpty) {
      _fail('Configuration VPN absente ou plateforme non prise en charge.');
      return false;
    }

    _setState(VpnState.connecting);
    var peerProvisioned = false;
    final normalizedToken = token.trim().toUpperCase();
    try {
      final permissionGranted = await requestPermission();
      if (!permissionGranted) {
        _lastErrorMessage = 'Autorisation VPN refusée sur Android.';
        _setState(VpnState.disconnected);
        return false;
      }

      final publicKey =
          await _channel.invokeMethod<String>('getWireGuardPublicKey');
      if (publicKey == null || publicKey.isEmpty) {
        _fail('Impossible de lire la clé WireGuard de cet appareil.');
        return false;
      }

      final provision =
          await _apiClient.provisionPeer(normalizedToken, publicKey);
      if (!provision.isSuccess || provision.data == null) {
        _fail(apiFailureMessage(provision.statusCode));
        return false;
      }
      peerProvisioned = true;
      final wireguard = provision.data!['wireguard'];
      if (wireguard is! Map) {
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _fail('Le serveur n’a pas renvoyé la configuration WireGuard.');
        return false;
      }

      final configuration = Map<String, dynamic>.from(wireguard);
      final tunnelStartedAt = DateTime.now().millisecondsSinceEpoch;
      final started = await _channel.invokeMethod<bool>(
            'startWireGuardTunnel',
            configuration,
          ) ??
          false;
      if (!started) {
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _fail('Android n’a pas pu démarrer le tunnel WireGuard.');
        return false;
      }

      var handshake = 0;
      for (var attempt = 0; attempt < 40; attempt++) {
        handshake = await _channel.invokeMethod<int>(
              'latestWireGuardHandshakeEpochMillis',
            ) ??
            0;
        if (isHandshakeFromAttempt(handshake, tunnelStartedAt)) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!isHandshakeFromAttempt(handshake, tunnelStartedAt)) {
        await _stopNativeTunnel();
        await _rollbackPeer(normalizedToken, peerProvisioned);
        _fail(
          'Aucun handshake WireGuard après 20 secondes. Vérifie Internet, le serveur et l’heure du téléphone.',
        );
        return false;
      }

      _activeToken = normalizedToken;
      _setState(VpnState.connected);
      return true;
    } on PlatformException catch (error) {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _fail(error.message?.trim().isNotEmpty == true
          ? error.message!.trim()
          : 'Android a refusé le démarrage du tunnel VPN.');
      return false;
    } on MissingPluginException {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _fail('Le module VPN Android est indisponible dans cette version.');
      return false;
    } catch (error) {
      await _stopNativeTunnel();
      await _rollbackPeer(normalizedToken, peerProvisioned);
      _fail('Échec de connexion VPN (${error.runtimeType}).');
      return false;
    }
  }

  static bool isHandshakeFromAttempt(
          int handshakeEpochMillis, int attemptStartedAtMillis) =>
      handshakeEpochMillis > 0 &&
      handshakeEpochMillis >= attemptStartedAtMillis;

  static String apiFailureMessage(int statusCode) {
    switch (statusCode) {
      case 0:
        return 'API NKC injoignable. Vérifie Internet et l’URL HTTPS du serveur.';
      case 400:
        return 'La requête de connexion est invalide. Vérifie le token et le compte.';
      case 401:
      case 403:
        return 'La clé API de l’application est refusée par le serveur.';
      case 404:
        return 'Token inconnu du serveur. Synchronise ton compte auprès de l’administrateur.';
      case 409:
        return 'Ce token est déjà lié à une autre clé WireGuard.';
      case 410:
        return 'Le forfait est expiré, révoqué ou sans quota disponible.';
      case 429:
        return 'Trop de tentatives auprès du serveur. Attends un peu puis réessaie.';
      case 503:
        return 'WireGuard est indisponible ou mal configuré sur le serveur.';
      default:
        return 'Le serveur a refusé le provisionnement (HTTP $statusCode).';
    }
  }

  Future<void> disconnect({String? token}) async {
    _lastErrorMessage = null;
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

  void _fail(String message) {
    _lastErrorMessage = message;
    _setState(VpnState.error);
  }

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }
}
