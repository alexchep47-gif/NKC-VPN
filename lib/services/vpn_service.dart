enum VpnState { disconnected, connecting, connected, error }

/// Abstraction VPN. Implémentation réelle bloquée tant que
/// protocole + hôte + port ne sont pas fournis ([À REMPLIR]).
class VpnService {
  VpnState state = VpnState.disconnected;

  Future<void> connect() async {
    // Pas de connexion réelle tant que le serveur n'est pas configuré.
    state = VpnState.error;
  }

  Future<void> disconnect() async {
    state = VpnState.disconnected;
  }
}
