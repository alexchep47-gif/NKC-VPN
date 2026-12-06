import 'package:flutter_test/flutter_test.dart';

import 'package:nkc_vpn/config/app_config.dart';
import 'package:nkc_vpn/services/vpn_service.dart';

void main() {
  test('bloque la connexion avec le message serveur non configuré', () async {
    final service = vpnServiceFromConfig(const AppConfig.generated());

    final result = await service.connect();

    expect(result.state, VpnConnectionState.blocked);
    expect(
      result.message,
      'Connexion bloquée : serveur non configuré. Remplis ton .env',
    );
    expect(service.state, VpnConnectionState.blocked);
  });

  test('bloque un protocole configuré mais non implémenté', () async {
    final values = <String, String>{
      'NKC_SERVER_HOST': 'vpn.example.test',
      'NKC_SERVER_PORT': '443',
      'NKC_PROTOCOL': 'protocol-a-decider',
      'NKC_API_BASE_URL': 'https://api.example.test',
      'NKC_API_KEY': 'test-key',
    };
    final service = vpnServiceFromConfig(AppConfig(values));

    final result = await service.connect();

    expect(result.state, VpnConnectionState.blocked);
    expect(result.message, contains('protocole VPN non configuré'));
  });

  test('une déconnexion d’un service bloqué revient à déconnecté', () async {
    final service = vpnServiceFromConfig(const AppConfig.generated());

    final result = await service.disconnect();

    expect(result.state, VpnConnectionState.disconnected);
    expect(service.state, VpnConnectionState.disconnected);
  });
}
