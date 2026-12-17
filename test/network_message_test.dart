import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nkc_vpn/services/network_status.dart';
import 'package:nkc_vpn/services/nkc_api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final unreachable = MockClient((_) async => throw http.ClientException('no route'));

  Future<String> failureMessage(NetworkReach reach) async {
    final api = NkcApiClient(
      baseUrl: 'https://nkc.test',
      client: unreachable,
      networkProbe: () async => reach,
    );
    try {
      await api.get('/v1/me');
    } on NkcApiException catch (error) {
      expect(error.statusCode, 0);
      return error.message;
    }
    fail('the request should have failed');
  }

  test('sans données ni Wi-Fi, le message le dit', () async {
    expect(await failureMessage(NetworkReach.offline), contains('Pas de connexion Internet'));
  });

  test('réseau sans Internet (forfait épuisé) : message dédié', () async {
    expect(await failureMessage(NetworkReach.noInternet), contains('forfait mobile épuisé'));
  });

  test('Internet présent : c’est bien le serveur qui ne répond pas', () async {
    expect(await failureMessage(NetworkReach.online), contains('Serveur indisponible'));
    expect(await failureMessage(NetworkReach.unknown), contains('Serveur indisponible'));
  });

  test('hors Android, la vérification répond « inconnu » sans planter', () async {
    expect(await NetworkStatus.check(), NetworkReach.unknown);
  });
}
