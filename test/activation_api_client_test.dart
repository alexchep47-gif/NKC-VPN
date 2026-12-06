import 'package:flutter_test/flutter_test.dart';

import 'package:nkc_vpn/config/app_config.dart';
import 'package:nkc_vpn/services/activation_api_client.dart';

void main() {
  test(
    'retourne un client indisponible si la configuration est incomplète',
    () {
      final client = activationClientFromConfig(const AppConfig.generated());

      expect(client, isA<UnavailableActivationApiClient>());
    },
  );

  test('lance une erreur claire avec le client indisponible', () async {
    const client = UnavailableActivationApiClient(
      reason: 'Configuration manquante',
    );

    await expectLater(
      client.activateToken('NKC-TEST-0001'),
      throwsA(
        isA<ActivationApiException>().having(
          (error) => error.message,
          'message',
          'Configuration manquante',
        ),
      ),
    );
  });

  test('refuse un token vide avant tout appel réseau', () async {
    final client = HttpActivationApiClient(
      endpoint: Uri.parse('https://example.invalid/activation'),
      apiKey: 'test-key',
    );

    addTearDown(client.close);

    await expectLater(
      client.activateToken('   '),
      throwsA(
        isA<ActivationApiException>().having(
          (error) => error.message,
          'message',
          'Le token ne peut pas être vide.',
        ),
      ),
    );
  });

  test('reconnaît les réponses HTTP réussies', () {
    const response = ActivationApiResponse(statusCode: 200, body: '{}');

    expect(response.isSuccess, isTrue);
    expect(
      const ActivationApiResponse(statusCode: 401, body: '{}').isSuccess,
      isFalse,
    );
  });
}
