import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/app_config.dart';

abstract interface class ActivationApiClient {
  Future<ActivationApiResponse> activateToken(String token);
}

class ActivationApiResponse {
  const ActivationApiResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

class ActivationApiException implements Exception {
  const ActivationApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UnavailableActivationApiClient implements ActivationApiClient {
  const UnavailableActivationApiClient({
    this.reason = 'API d’activation non configurée.',
  });

  final String reason;

  @override
  Future<ActivationApiResponse> activateToken(String token) {
    return Future<ActivationApiResponse>.error(ActivationApiException(reason));
  }
}

class HttpActivationApiClient implements ActivationApiClient {
  HttpActivationApiClient({
    required this.endpoint,
    required this.apiKey,
    HttpClient? httpClient,
  }) : _httpClient = httpClient ?? HttpClient();

  final Uri endpoint;
  final String apiKey;
  final HttpClient _httpClient;

  @override
  Future<ActivationApiResponse> activateToken(String token) async {
    final normalizedToken = token.trim();
    if (normalizedToken.isEmpty) {
      throw const ActivationApiException('Le token ne peut pas être vide.');
    }

    try {
      final request = await _httpClient
          .postUrl(endpoint)
          .timeout(const Duration(seconds: 15));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.write(jsonEncode(<String, String>{'token': normalizedToken}));

      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response.transform(utf8.decoder).join();
      return ActivationApiResponse(statusCode: response.statusCode, body: body);
    } on TimeoutException {
      throw const ActivationApiException(
        'Le serveur n’a pas répondu à temps. Réessaie plus tard.',
      );
    } on SocketException {
      throw const ActivationApiException(
        'Serveur inaccessible. Vérifie ta connexion internet.',
      );
    } on ActivationApiException {
      rethrow;
    } catch (_) {
      throw const ActivationApiException(
        'Une erreur réseau est survenue pendant l’activation.',
      );
    }
  }

  void close() => _httpClient.close(force: true);
}

ActivationApiClient activationClientFromConfig(AppConfig config) {
  if (!config.canConnect) {
    return const UnavailableActivationApiClient(
      reason:
          'Activation bloquée : serveur ou API non configuré. Remplis ton .env',
    );
  }

  final rawEndpoint = config.value('NKC_API_BASE_URL').trim();
  final endpoint = Uri.tryParse(rawEndpoint);
  if (endpoint == null || !endpoint.hasScheme) {
    return const UnavailableActivationApiClient(
      reason: 'URL API invalide. Vérifie NKC_API_BASE_URL dans ton .env.',
    );
  }

  return HttpActivationApiClient(
    endpoint: endpoint,
    apiKey: config.value('NKC_API_KEY'),
  );
}
