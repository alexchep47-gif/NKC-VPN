import '../domain/token_entitlement.dart';

abstract interface class SessionStore {
  TokenEntitlement? get current;

  void save(TokenEntitlement entitlement);

  void clear();
}

/// Stockage temporaire volontairement non persistant.
///
/// Tant que la politique de stockage et le besoin de reconnexion ne sont pas
/// confirmés, aucun token n’est écrit sur le disque ou dans les préférences.
class MemorySessionStore implements SessionStore {
  TokenEntitlement? _current;

  @override
  TokenEntitlement? get current => _current;

  @override
  void save(TokenEntitlement entitlement) {
    _current = entitlement;
  }

  @override
  void clear() {
    _current = null;
  }
}
