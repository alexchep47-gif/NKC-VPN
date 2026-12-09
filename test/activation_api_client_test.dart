import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nkc_vpn/services/activation_api_client.dart';

void main() {
  const publicKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
  const token = 'NKC-AB12-CD34-EF56-GH78-IJ90-KL12';

  test('activation returns null when API not configured', () async {
    const client = ActivationApiClient();
    final result = await client.activate('NKC-123456');
    expect(result, isNull);
  });

  test('provisionPeer posts the public key and bearer key', () async {
    late http.Request received;
    final client = MockClient((request) async {
      received = request;
      return http.Response(
        jsonEncode({
          'ok': true,
          'wireguard': {'clientAddress': '10.8.0.5/32'},
        }),
        201,
      );
    });
    final api = ActivationApiClient(
      baseUrl: 'https://vpn.example.test:8443',
      apiKey: 'app-key',
      httpClient: client,
    );

    final response = await api.provisionPeer(token.toLowerCase(), publicKey);

    expect(response.statusCode, 201);
    expect(received.method, 'POST');
    expect(received.url.path, '/wireguard/peers');
    expect(received.headers['authorization'], 'Bearer app-key');
    expect(jsonDecode(received.body), {
      'token': token,
      'publicKey': publicKey,
    });
    client.close();
  });

  test('removePeer accepts an idempotent no-content response', () async {
    late http.Request received;
    final client = MockClient((request) async {
      received = request;
      return http.Response('', 204);
    });
    final api = ActivationApiClient(
      baseUrl: 'https://vpn.example.test:8443/',
      apiKey: 'app-key',
      httpClient: client,
    );

    final response = await api.removePeer(token);

    expect(response.statusCode, 204);
    expect(response.isSuccess, isTrue);
    expect(received.method, 'DELETE');
    expect(received.url.path, '/wireguard/peers');
    expect(jsonDecode(received.body), {'token': token});
    client.close();
  });

  test('provisionPeer rejects a malformed public key before making a request',
      () async {
    var requestCount = 0;
    final client = MockClient((_) async {
      requestCount++;
      return http.Response('{}', 201);
    });
    final api = ActivationApiClient(
      baseUrl: 'https://vpn.example.test:8443',
      httpClient: client,
    );

    final response = await api.provisionPeer(token, 'not-a-wireguard-key');

    expect(response.statusCode, 0);
    expect(requestCount, 0);
    client.close();
  });
}
