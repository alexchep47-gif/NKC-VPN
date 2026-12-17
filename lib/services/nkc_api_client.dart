import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import 'network_status.dart';

class NkcApiException implements Exception {
  const NkcApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'NkcApiException($statusCode): $message';
}

class NkcApiClient {
  NkcApiClient({
    String? baseUrl,
    http.Client? client,
    Future<NetworkReach> Function()? networkProbe,
  })  : baseUrl = (baseUrl ?? const AppConfig().apiBaseUrl).trim(),
        _client = client ?? http.Client(),
        _networkProbe = networkProbe ?? NetworkStatus.check;

  static final NkcApiClient instance = NkcApiClient();

  final String baseUrl;
  final http.Client _client;
  final Future<NetworkReach> Function() _networkProbe;

  Uri _uri(String path) {
    final parsed = Uri.tryParse(baseUrl);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      throw const NkcApiException(0, 'Adresse API indisponible.');
    }
    return parsed.resolve(path.startsWith('/') ? path : '/$path');
  }

  Future<Map<String, dynamic>> get(
    String path, {
    String? bearer,
    Duration timeout = const Duration(seconds: 12),
  }) =>
      _send('GET', path, bearer: bearer, timeout: timeout);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    String? bearer,
    Duration timeout = const Duration(seconds: 15),
  }) =>
      _send('POST', path, body: body, bearer: bearer, timeout: timeout);

  Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
    String? bearer,
    Duration timeout = const Duration(seconds: 15),
  }) =>
      _send('PUT', path, body: body, bearer: bearer, timeout: timeout);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? bearer,
    required Duration timeout,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (bearer != null && bearer.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearer';
    }
    late final http.Response response;
    try {
      final request = http.Request(method, _uri(path))..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on NkcApiException {
      rethrow;
    } catch (_) {
      // Sans forfait ni Wi-Fi, le serveur n’est pas en cause : le dire clairement.
      final reach = await _networkProbe();
      throw NkcApiException(
        0,
        NetworkStatus.explain(reach) ?? 'Serveur indisponible. Vérifie Internet et réessaie.',
      );
    }

    Map<String, dynamic> decoded = const {};
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, dynamic>) decoded = value;
    } catch (_) {
      // Non-JSON error bodies are intentionally discarded.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded['detail'];
      final message = detail is String
          ? detail
          : (detail is Map && detail['message'] is String
              ? detail['message'] as String
              : 'La requête a échoué.');
      throw NkcApiException(response.statusCode, message);
    }
    return decoded;
  }
}

class ClientSessionService {
  ClientSessionService._();
  static final ClientSessionService instance = ClientSessionService._();

  static const _deviceKey = 'nkc_device_id';
  static const MethodChannel _platform = MethodChannel('nkc.vpn/permissions');

  /// ANDROID_ID : le même après une réinstallation sur ce téléphone, différent
  /// sur un autre. Le jeton reste donc lié au téléphone, pas à l’installation.
  static Future<String?> _hardwareDeviceId() async {
    try {
      final id = await _platform.invokeMethod<String>('deviceId');
      if (id == null || id.length < 8) return null;
      return 'android-$id';
    } catch (_) {
      return null;
    }
  }
  NkcApiClient _api = NkcApiClient.instance;
  String? _accessToken;
  Map<String, dynamic>? _entitlement;

  String? get accessToken => _accessToken;
  Map<String, dynamic>? get entitlement => _entitlement;
  String? get referralCode => _entitlement?['referralCode'] as String?;

  @visibleForTesting
  void useApiForTesting(NkcApiClient api) {
    _api = api;
    clear();
  }

  Future<Map<String, dynamic>> open(String token) async {
    final prefs = await SharedPreferences.getInstance();
    // Un identifiant déjà enregistré est gardé : le compte y est déjà lié.
    var deviceId = prefs.getString(_deviceKey);
    if (deviceId == null || deviceId.length < 16) {
      deviceId = await _hardwareDeviceId() ?? const Uuid().v4();
      await prefs.setString(_deviceKey, deviceId);
    }
    final response = await _api.post(
      '/v1/session',
      body: {'token': token, 'deviceId': deviceId},
    );
    final bearer = response['accessToken'];
    if (bearer is! String || bearer.isEmpty) {
      throw const NkcApiException(502, 'Réponse de session invalide.');
    }
    _accessToken = bearer;
    final entitlement = response['entitlement'];
    _entitlement = entitlement is Map<String, dynamic> ? entitlement : null;
    return response;
  }

  Future<Map<String, dynamic>> refresh() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    final response = await _api.get('/v1/me', bearer: bearer);
    final entitlement = response['entitlement'];
    if (entitlement is Map<String, dynamic>) _entitlement = entitlement;
    return response;
  }

  Future<Map<String, dynamic>> refreshFor(String token) async {
    if (_accessToken == null) await open(token);
    try {
      return await refresh();
    } on NkcApiException catch (error) {
      if (error.statusCode != 401) rethrow;
      await open(token);
      return refresh();
    }
  }

  Future<Map<String, dynamic>> profile() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    return _api.post('/v1/profile', bearer: bearer);
  }

  Future<Map<String, dynamic>> profileFor(String token) async {
    try {
      if (_accessToken == null) await open(token);
      return await profile();
    } on NkcApiException catch (error) {
      if (error.statusCode != 401) rethrow;
      await open(token);
      return profile();
    }
  }

  Future<Map<String, dynamic>> applyReferral(String code) async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    return _api.post('/api/referral/apply', bearer: bearer, body: {'code': code});
  }

  Future<Map<String, dynamic>> validateReferral() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    return _api.post('/api/referral/validate', bearer: bearer);
  }

  Future<Map<String, dynamic>> referralStats() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    return _api.get('/api/referral/stats', bearer: bearer);
  }

  Future<Map<String, dynamic>> referralHistory() async {
    final bearer = _accessToken;
    if (bearer == null) throw const NkcApiException(401, 'Session utilisateur absente.');
    return _api.get('/api/referral/history', bearer: bearer);
  }

  void clear() {
    _accessToken = null;
    _entitlement = null;
  }
}
