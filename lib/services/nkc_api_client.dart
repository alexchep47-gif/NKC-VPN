import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Client HTTP pour l’API prod NKC (WireGuard only).
/// La clé privée n’est jamais envoyée.
class NkcApiClient {
  NkcApiClient({AppConfig? config})
      : baseUrl = (config ?? const AppConfig()).apiBaseUrl;

  final String baseUrl;

  static final NkcApiClient instance = NkcApiClient();

  Uri? _uri(String path, [Map<String, String>? query]) {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      return null;
    }
    final basePath = parsed.path.replaceFirst(RegExp(r'/$'), '');
    return parsed.replace(
      path: '$basePath$path',
      queryParameters: query,
    );
  }

  Future<Map<String, dynamic>?> register({
    required String token,
    required String publicKey,
    String? appareil,
  }) async {
    final uri = _uri('/register');
    if (uri == null) return null;
    try {
      final res = await http
          .post(
            uri,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'token': token.trim().toUpperCase(),
              'publicKey': publicKey.trim(),
              if (appareil != null) 'appareil': appareil,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> status(String token) async {
    final uri = _uri('/status', {'token': token.trim().toUpperCase()});
    if (uri == null) return null;
    try {
      final res = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> health() async {
    final uri = _uri('/health');
    if (uri == null) return false;
    try {
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
