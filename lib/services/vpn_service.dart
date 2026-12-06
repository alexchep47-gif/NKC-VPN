import '../config/app_config.dart';

enum VpnConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  blocked,
  error,
}

class VpnConnectionResult {
  const VpnConnectionResult({required this.state, required this.message});

  final VpnConnectionState state;
  final String message;

  bool get isConnected => state == VpnConnectionState.connected;
  bool get isBlocked => state == VpnConnectionState.blocked;
}

abstract interface class VpnService {
  VpnConnectionState get state;

  Future<VpnConnectionResult> connect();

  Future<VpnConnectionResult> disconnect();
}

class UnconfiguredVpnService implements VpnService {
  UnconfiguredVpnService({required this.message});

  final String message;
  VpnConnectionState _state = VpnConnectionState.blocked;

  @override
  VpnConnectionState get state => _state;

  @override
  Future<VpnConnectionResult> connect() async {
    _state = VpnConnectionState.blocked;
    return VpnConnectionResult(state: _state, message: message);
  }

  @override
  Future<VpnConnectionResult> disconnect() async {
    _state = VpnConnectionState.disconnected;
    return const VpnConnectionResult(
      state: VpnConnectionState.disconnected,
      message: 'Connexion déjà arrêtée.',
    );
  }
}

VpnService vpnServiceFromConfig(AppConfig config) {
  if (!config.canConnect) {
    return UnconfiguredVpnService(
      message: 'Connexion bloquée : serveur non configuré. Remplis ton .env',
    );
  }

  final protocol = config.value('NKC_PROTOCOL').trim().toLowerCase();
  return UnconfiguredVpnService(
    message:
        'Connexion bloquée : protocole VPN non configuré ou non pris en charge '
        'pour la v1 ($protocol).',
  );
}
