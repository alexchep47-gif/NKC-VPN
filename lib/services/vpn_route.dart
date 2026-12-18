/// Voie d’accès au serveur VPN.
///
/// - Standard : VLESS/Reality, la voie habituelle.
/// - Orange : VLESS + WebSocket + TLS sur le port 80, pour les réseaux qui ne
///   laissent passer que le web classique.
/// - MTN : la même chose sur le port 443.
/// - Auto : essaie la dernière voie qui a marché, puis les autres.
class VpnRoute {
  const VpnRoute._(this.id);

  final String id;

  static const auto = VpnRoute._('auto');
  static const standard = VpnRoute._('standard');
  static const orange = VpnRoute._('orange');
  static const mtn = VpnRoute._('mtn');

  static const values = [auto, standard, orange, mtn];

  static VpnRoute parse(String? id) =>
      values.firstWhere((route) => route.id == id, orElse: () => auto);

  String label(bool english) => switch (id) {
        'standard' => 'Standard',
        'orange' => 'Orange',
        'mtn' => 'MTN',
        _ => english ? 'Automatic' : 'Automatique',
      };

  String description(bool english) => switch (id) {
        'standard' => english ? 'Reality, the usual way' : 'Reality, la voie habituelle',
        'orange' => english ? 'WebSocket + TLS, port 80' : 'WebSocket + TLS, port 80',
        'mtn' => english ? 'WebSocket + TLS, port 443' : 'WebSocket + TLS, port 443',
        _ => english
            ? 'Tries each way until one works'
            : 'Essaie chaque voie jusqu’à ce qu’une marche',
      };
}

/// Profils à essayer, dans l’ordre, pour la voie choisie.
///
/// [profile] est celui que renvoie l’API : la voie Reality à la racine, les autres
/// dans `routes` (même compte). Une voie que le serveur ne propose pas encore est
/// remplacée par Standard, pour ne jamais rester sans connexion.
List<({String id, Map<String, dynamic> profile})> candidateProfiles(
  Map<String, dynamic> profile,
  VpnRoute choice, {
  String? lastWorking,
}) {
  final standard = Map<String, dynamic>.of(profile)..remove('routes');
  final others = <String, Map<String, dynamic>>{};
  final routes = profile['routes'];
  if (routes is List) {
    for (final route in routes) {
      if (route is! Map) continue;
      final id = route['id'];
      if (id is! String || id.isEmpty || id == 'standard') continue;
      others[id] = {
        ...standard,
        ...route.cast<String, dynamic>(),
        // Le compte reste celui du profil, même si la voie n’en précise pas.
        'uuid': route['uuid'] ?? standard['uuid'],
      };
    }
  }

  if (choice != VpnRoute.auto) {
    final chosen = others[choice.id];
    return [(id: chosen == null ? 'standard' : choice.id, profile: chosen ?? standard)];
  }
  final ordered = <({String id, Map<String, dynamic> profile})>[
    (id: 'standard', profile: standard),
    for (final entry in others.entries) (id: entry.key, profile: entry.value),
  ];
  final index = ordered.indexWhere((candidate) => candidate.id == lastWorking);
  if (index > 0) ordered.insert(0, ordered.removeAt(index));
  return ordered;
}
