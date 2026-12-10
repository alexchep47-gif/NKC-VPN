import 'package:flutter/foundation.dart';

enum VpnState { disconnected, connecting, connected, error }

/// Contrôleur de connexion partagé par toute l’application.
///
/// Aucun tunnel natif n’est démarré par cette version. La pile réseau serveur
/// reste VLESS/Reality via Xray sur le port 443.
class VpnService extends ChangeNotifier {
  VpnService._internal();
  factory VpnService() => instance;
  static final VpnService instance = VpnService._internal();

  VpnState _state = VpnState.disconnected;
  String? _lastErrorMessage;

  VpnState get state => _state;
  bool get isConnected => _state == VpnState.connected;
  String? get lastErrorMessage => _lastErrorMessage;

  Stream<VpnState> get vpnStageSnapshot => const Stream<VpnState>.empty();

  static VpnState? stateForNativeStage(Object? stage) => null;

  void applyNativeStage(Object? stage) {
    // Conservé pour la compatibilité UI, sans pont natif ni tunnel persistant.
  }

  Future<void> refresh() async {
    _setState(VpnState.disconnected);
  }

  Future<bool> requestPermission() async => false;

  Future<bool> connect({required String token}) async {
    _lastErrorMessage =
        'La connexion VLESS/Reality n’est pas disponible dans cette version.';
    _setState(VpnState.error);
    return false;
  }

  static String apiFailureMessage(int statusCode) =>
      'La connexion réseau n’est pas disponible dans cette version (HTTP $statusCode).';

  Future<void> disconnect({String? token}) async {
    _lastErrorMessage = null;
    _setState(VpnState.disconnected);
  }

  void markDisconnected() => _setState(VpnState.disconnected);

  void _setState(VpnState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }
}
