import 'package:shared_preferences/shared_preferences.dart';

import 'nkc_api_client.dart';

/// Applique la réponse /status de l’API dans SharedPreferences (UI Accueil).
class SessionSyncService {
  SessionSyncService._();
  static final SessionSyncService instance = SessionSyncService._();

  Map<String, dynamic>? lastWireguard;
  bool canConnect = false;

  Future<Map<String, dynamic>?> sync(String token) async {
    final data = await NkcApiClient.instance.status(token);
    if (data == null) return null;

    final prefs = await SharedPreferences.getInstance();
    final active = data['active'] == true || data['can_connect'] == true;
    canConnect = data['can_connect'] == true;
    final plan = data['plan'] as Map<String, dynamic>?;
    lastWireguard = data['wireguard'] as Map<String, dynamic>?;

    if (active && plan != null) {
      final quota = (plan['quota_go'] as num?)?.toDouble() ?? 0;
      final consumed = (plan['consumed_go'] as num?)?.toDouble() ?? 0;
      final remaining = (quota - consumed).clamp(0, 99999).toDouble();
      final name = plan['name'] as String? ?? plan['plan_name'] as String?;
      final expIso = plan['expires_at'] as String?;
      String? expLabel;
      if (expIso != null) {
        try {
          final d = DateTime.parse(expIso).toLocal();
          expLabel =
              '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
        } catch (_) {
          expLabel = expIso;
        }
      }
      await prefs.setBool('nkc_has_plan', true);
      await prefs.setDouble('nkc_remaining_gb', remaining);
      await prefs.setDouble('nkc_used_gb', consumed);
      await prefs.setDouble('nkc_total_gb', quota);
      if (name != null) await prefs.setString('nkc_plan_name', name);
      if (expLabel != null) await prefs.setString('nkc_expires_at', expLabel);
      final bw = (plan['bandwidth_mbps'] as num?)?.toDouble();
      if (bw != null) await prefs.setDouble('nkc_bandwidth_mbps', bw);
    } else if (data['active'] == false) {
      // Ne pas effacer brutalement si offline API — seulement si réponse claire inactive
      if (data.containsKey('can_connect') && data['can_connect'] == false) {
        final reason = data['reason'] as String?;
        if (reason == 'inactive_or_expired' || reason == 'unknown_token') {
          await prefs.setBool('nkc_has_plan', false);
        }
      }
    }
    return data;
  }

  /// Assemble un fichier de config WireGuard (clé privée locale + payload serveur).
  String? buildConfigFile(String privateKey) {
    final wg = lastWireguard;
    if (wg == null) return null;
    final address = wg['ip'] as String? ?? '';
    final dns = wg['dns'] as String? ?? '1.1.1.1';
    final mtu = wg['mtu']?.toString() ?? '1280';
    final serverPub = wg['serverPublicKey'] as String? ?? '';
    final endpoint = wg['endpoint'] as String? ?? '';
    final allowed = wg['allowedIps'] as String? ?? '0.0.0.0/0';
    final keepalive = wg['persistentKeepalive']?.toString() ?? '25';
    if (address.isEmpty || serverPub.isEmpty || endpoint.isEmpty) return null;
    return '''
[Interface]
PrivateKey = $privateKey
Address = $address
DNS = $dns
MTU = $mtu

[Peer]
PublicKey = $serverPub
Endpoint = $endpoint
AllowedIPs = $allowed
PersistentKeepalive = $keepalive
'''.trim();
  }
}
