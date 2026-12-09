import 'dart:convert';

import 'package:http/http.dart' as http;

class ActivationApiResponse {
  const ActivationApiResponse({required this.statusCode, this.data});

  final int statusCode;
  final Map<String, dynamic>? data;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// Client défensif pour l’API d’activation, de statut et de provisioning NKC.
class ActivationApiClient {
  const ActivationApiClient({
    this.baseUrl = '',
    this.apiKey = '',
    this.httpClient,
  });

  final String baseUrl;
  final String apiKey;
  final http.Client? httpClient;

  Future<Map<String, dynamic>?> activate(String token) async {
    final response = await activateResult(token);
    return response.isSuccess ? response.data : null;
  }

  Future<ActivationApiResponse> activateResult(String token) async {
    final normalizedToken = _normalizeToken(token);
    final uri = _endpoint('/activate');
    if (uri == null || normalizedToken == null) {
      return const ActivationApiResponse(statusCode: 0);
    }
    return _post(uri, {'token': normalizedToken});
  }

  Future<Map<String, dynamic>?> status(String token) async {
    final response = await statusResult(token);
    return response.isSuccess ? response.data : null;
  }

  Future<ActivationApiResponse> statusResult(String token) async {
    final normalizedToken = _normalizeToken(token);
    final base = _endpoint('/status');
    if (base == null || normalizedToken == null) {
      return const ActivationApiResponse(statusCode: 0);
    }
    final uri = base.replace(queryParameters: {'token': normalizedToken});
    try {
      final response = await (httpClient?.get(uri, headers: _headers()) ??
              http.get(uri, headers: _headers()))
          .timeout(const Duration(seconds: 8));
      return ActivationApiResponse(
        statusCode: response.statusCode,
        data: _decodeMap(response.body),
      );
    } catch (_) {
      return const ActivationApiResponse(statusCode: 0);
    }
  }

  Future<ActivationApiResponse> provisionPeer(
    String token,
    String publicKey,
  ) async {
    final normalizedToken = _normalizeToken(token);
    final normalizedKey = publicKey.trim();
    final uri = _endpoint('/wireguard/peers');
    if (uri == null ||
        normalizedToken == null ||
        !RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(normalizedKey)) {
      return const ActivationApiResponse(statusCode: 0);
    }
    return _post(uri, {'token': normalizedToken, 'publicKey': normalizedKey});
  }

  Future<ActivationApiResponse> removePeer(String token) async {
    final normalizedToken = _normalizeToken(token);
    final uri = _endpoint('/wireguard/peers');
    if (uri == null || normalizedToken == null) {
      return const ActivationApiResponse(statusCode: 0);
    }
    try {
      final response = await (httpClient?.delete(
                uri,
                headers: _headers(),
                body: jsonEncode({'token': normalizedToken}),
              ) ??
              http.delete(
                uri,
                headers: _headers(),
                body: jsonEncode({'token': normalizedToken}),
              ))
          .timeout(const Duration(seconds: 8));
      return ActivationApiResponse(
        statusCode: response.statusCode,
        data: _decodeMap(response.body),
      );
    } catch (_) {
      return const ActivationApiResponse(statusCode: 0);
    }
  }

  Future<ActivationApiResponse> _post(
    Uri uri,
    Map<String, dynamic> payload,
  ) async {
    try {
      final body = jsonEncode(payload);
      final response = await (httpClient?.post(
                uri,
                headers: _headers(),
                body: body,
              ) ??
              http.post(uri, headers: _headers(), body: body))
          .timeout(const Duration(seconds: 8));
      return ActivationApiResponse(
        statusCode: response.statusCode,
        data: _decodeMap(response.body),
      );
    } catch (_) {
      return const ActivationApiResponse(statusCode: 0);
    }
  }

  Map<String, String> _headers() {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (apiKey.trim().isNotEmpty && !_isPlaceholder(apiKey)) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }
    return headers;
  }

  String? _normalizeToken(String value) {
    final normalized = value.trim().toUpperCase();
    if (normalized.isEmpty || normalized.length > 128) return null;
    return normalized;
  }

  Uri? _endpoint(String path) {
    final raw = baseUrl.trim();
    if (raw.isEmpty || _isPlaceholder(raw)) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      return null;
    }
    return parsed.replace(
      path: '${parsed.path.replaceFirst(RegExp(r'/$'), '')}$path',
    );
  }

  static Map<String, dynamic>? _decodeMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final detail = decoded['detail'];
      if (detail is Map<String, dynamic>) return detail;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  static bool _isPlaceholder(String value) => value.contains('[À REMPLIR');
}
