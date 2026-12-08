import 'dart:convert';

import 'package:http/http.dart' as http;

/// Client minimal et défensif pour l’API d’activation NKC.
class ActivationApiClient {
  const ActivationApiClient({this.baseUrl = '', this.apiKey = ''});

  final String baseUrl;
  final String apiKey;

  Future<Map<String, dynamic>?> activate(String token) async {
    final normalizedToken = token.trim().toUpperCase();
    final uri = _endpoint('/activate');
    if (uri == null || normalizedToken.isEmpty || normalizedToken.length > 128) {
      return null;
    }

    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (apiKey.trim().isNotEmpty && !_isPlaceholder(apiKey)) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }

    try {
      final response = await http
          .post(
            uri,
            headers: headers,
            body: jsonEncode({'token': normalizedToken}),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Uri? _endpoint(String path) {
    final raw = baseUrl.trim();
    if (raw.isEmpty || _isPlaceholder(raw)) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      return null;
    }
    return parsed.replace(path: '${parsed.path.replaceFirst(RegExp(r'/$'), '')}$path');
  }

  static bool _isPlaceholder(String value) => value.contains('[À REMPLIR');
}
