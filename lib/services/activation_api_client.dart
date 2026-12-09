import 'nkc_api_client.dart';

/// Client d’activation réel. Il ne fabrique jamais d’entitlement local.
class ActivationApiClient {
  const ActivationApiClient({this.baseUrl = ''});

  final String baseUrl;

  Future<Map<String, dynamic>?> activate(String token) async {
    if (baseUrl.isEmpty || baseUrl.contains('[À REMPLIR')) return null;
    final api = NkcApiClient(baseUrl: baseUrl);
    final session = await api.post(
      '/v1/session',
      body: {'token': token, 'deviceId': 'activation-client-$token'},
    );
    final accessToken = session['accessToken'];
    if (accessToken is! String || accessToken.isEmpty) return null;
    return api.post('/v1/profile', bearer: accessToken);
  }
}
