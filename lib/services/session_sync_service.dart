import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import 'nkc_api_client.dart';
import 'notification_service.dart';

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
    final planValue = data['plan'];
    final plan = planValue is Map<String, dynamic> ? planValue : null;
    lastWireguard = data['wireguard'] is Map<String, dynamic>
        ? data['wireguard'] as Map<String, dynamic>
        : null;

    if (plan != null) {
      final quota = (plan['quota_go'] as num?)?.toDouble() ?? 0;
      final consumed = (plan['consumed_go'] as num?)?.toDouble() ?? 0;
      final remaining = (quota - consumed).clamp(0, 99999).toDouble();
      final name = plan['name'] as String? ?? plan['plan_name'] as String?;
      final expiresAt = plan['expires_at'] as String?;
      String? expirationLabel;
      if (expiresAt != null) {
        try {
          final date = DateTime.parse(expiresAt).toLocal();
          expirationLabel =
              '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
        } catch (_) {
          expirationLabel = expiresAt;
        }
      }

      await prefs.setBool('nkc_has_plan', active);
      await prefs.setDouble('nkc_remaining_gb', remaining);
      await prefs.setDouble('nkc_used_gb', consumed);
      await prefs.setDouble('nkc_total_gb', quota);
      if (name != null) await prefs.setString('nkc_plan_name', name);
      if (expirationLabel != null) {
        await prefs.setString('nkc_expires_at', expirationLabel);
      }
      final bandwidth = (plan['bandwidth_mbps'] as num?)?.toDouble();
      if (bandwidth != null) {
        await prefs.setDouble('nkc_bandwidth_mbps', bandwidth);
      }

      if (active) {
        final activationId = plan['activated_at'] as String? ??
            '${name ?? 'NKC'}:${expiresAt ?? ''}';
        final notificationKey =
            'nkc_last_activation_notified_${token.trim().toUpperCase()}';
        final lastNotification = prefs.getString(notificationKey);
        if (activationId.isNotEmpty && activationId != lastNotification) {
          await prefs.setString(notificationKey, activationId);
          final unlimited = name?.toUpperCase().contains('ILLIMIT') == true ||
              name?.toUpperCase().contains('UNLIMIT') == true;
          await NkcNotifications.instance.showPlanActivated(
            planName: name ?? 'NKC VPN',
            gbLabel: S.formatGb(remaining, unlimited: unlimited),
          );
        }
      }
    } else if (data['active'] == false) {
      final reason = data['reason'] as String?;
      if (reason == 'inactive_or_expired' || reason == 'unknown_token') {
        await prefs.setBool('nkc_has_plan', false);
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
