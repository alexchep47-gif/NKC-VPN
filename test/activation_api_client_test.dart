import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nkc_vpn/services/activation_api_client.dart';

void main() {
  const token = 'NKC-AB12-CD34-EF56-GH78-IJ90-KL12';

  test('activation returns null when API not configured', () async {
    const client = ActivationApiClient();
    final result = await client.activate('NKC-123456');
    expect(result, isNull);
  });

  test('activate posts a normalized token and bearer key', () async {
    late http.Request received;
    final client = MockClient((request) async {
      received = request;
      return http.Response(
        jsonEncode({'ok': true, 'status': 'active'}),
        200,
      );
    });
    final api = ActivationApiClient(
      baseUrl: 'https://vpn.example.test:8443',
      apiKey: 'app-key',
      httpClient: client,
    );

    final response = await api.activateResult(token.toLowerCase());

    expect(response.statusCode, 200);
    expect(received.method, 'POST');
    expect(received.url.path, '/activate');
    expect(received.headers['authorization'], 'Bearer app-key');
    expect(jsonDecode(received.body), {'token': token});
    client.close();
  });

  test('status reads the normalized token and preserves server status', () async {
    late http.Request received;
    final client = MockClient((request) async {
      received = request;
      return http.Response(
        jsonEncode({'ok': true, 'status': 'active', 'remainingGb': 5}),
        200,
      );
    });
    final api = ActivationApiClient(
      baseUrl: 'https://vpn.example.test:8443/',
      apiKey: 'app-key',
      httpClient: client,
    );

    final response = await api.statusResult(token.toLowerCase());

    expect(response.statusCode, 200);
    expect(received.method, 'GET');
    expect(received.url.path, '/status');
    expect(received.url.queryParameters['token'], token);
    expect(response.data?['status'], 'active');
    client.close();
  });
}
