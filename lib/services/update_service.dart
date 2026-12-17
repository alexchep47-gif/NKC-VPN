import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.releaseUrl,
    required this.apkUrl,
    required this.notes,
    this.sha256Url,
    this.apkSize,
  });

  final String latestVersion;
  final String currentVersion;
  final String releaseUrl;
  final String? apkUrl;

  /// Empreinte SHA-256 publiée par la CI à côté de l’APK.
  final String? sha256Url;
  final int? apkSize;
  final String notes;

  bool get isNewer => _cmp(latestVersion, currentVersion) > 0;

  /// La mise à jour peut se faire dans l’appli : APK et empreinte publiés.
  bool get canInstallInApp => apkUrl != null && sha256Url != null;

  static int _cmp(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final n = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < n; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }
}

enum InstallOutcome {
  /// L’installateur Android est ouvert : l’utilisateur confirme.
  started,

  /// Android demande d’autoriser NKC VPN à installer des applications (une fois).
  needsPermission,
}

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Mise à jour OTA depuis les Releases GitHub : téléchargement dans l’appli,
/// vérification SHA-256, puis installateur Android (qui vérifie la signature).
class UpdateService {
  UpdateService({http.Client? client, MethodChannel? channel, Future<String> Function()? currentVersion})
      : _client = client ?? http.Client(),
        _channel = channel ?? const MethodChannel('nkc.vpn/permissions'),
        _currentVersion = currentVersion;

  static const String releasesApi =
      'https://api.github.com/repos/alexchep47-gif/NKC-VPN/releases/latest';

  final http.Client _client;
  final MethodChannel _channel;
  final Future<String> Function()? _currentVersion;

  Future<String> _installedVersion() async =>
      _currentVersion != null ? await _currentVersion() : (await PackageInfo.fromPlatform()).version;

  Future<UpdateInfo?> check() async {
    try {
      final current = await _installedVersion();
      final res = await _client.get(
        Uri.parse(releasesApi),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (data['tag_name'] as String? ?? '').replaceFirst('v', '');
      final htmlUrl = data['html_url'] as String? ??
          'https://github.com/alexchep47-gif/NKC-VPN/releases';
      final body = data['body'] as String? ?? '';
      String? apk;
      String? apkName;
      int? size;
      final assets = (data['assets'] as List<dynamic>? ?? []).whereType<Map>().toList();
      for (final a in assets) {
        final name = a['name']?.toString() ?? '';
        final url = a['browser_download_url']?.toString();
        if (name.endsWith('.apk') && url != null) {
          apk = url;
          apkName = name;
          size = (a['size'] as num?)?.toInt();
          break;
        }
      }
      String? checksum;
      for (final a in assets) {
        if (apkName != null && a['name'] == '$apkName.sha256') {
          checksum = a['browser_download_url']?.toString();
        }
      }
      return UpdateInfo(
        latestVersion: tag.isEmpty ? current : tag,
        currentVersion: current,
        releaseUrl: htmlUrl,
        apkUrl: apk,
        sha256Url: checksum,
        apkSize: size,
        notes: body,
      );
    } catch (_) {
      return null;
    }
  }

  /// Télécharge l’APK dans le dossier des mises à jour et vérifie son empreinte.
  /// Renvoie le chemin du fichier vérifié.
  Future<String> download(UpdateInfo info, {void Function(double progress)? onProgress}) async {
    final apkUrl = info.apkUrl;
    final shaUrl = info.sha256Url;
    if (apkUrl == null || shaUrl == null) {
      throw const UpdateException('Cette version ne peut pas être vérifiée : télécharge-la depuis le site.');
    }
    final String expected;
    try {
      final res = await _client.get(Uri.parse(shaUrl)).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw const UpdateException('Empreinte de la mise à jour introuvable.');
      expected = res.body.trim().split(RegExp(r'\s+')).first.toLowerCase();
    } on UpdateException {
      rethrow;
    } catch (_) {
      throw const UpdateException('Téléchargement impossible. Vérifie Internet et réessaie.');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
      throw const UpdateException('Empreinte de la mise à jour invalide.');
    }

    final dir = await _channel.invokeMethod<String>('updateDirectory');
    if (dir == null) throw const UpdateException('Dossier de mise à jour indisponible.');
    final file = File('$dir/NKC-VPN-v${info.latestVersion}.apk');
    if (await file.exists() && await _sha256(file) == expected) {
      onProgress?.call(1);
      return file.path;
    }

    final part = File('${file.path}.part');
    final sink = part.openWrite();
    final digestSink = _DigestSink();
    final hasher = sha256.startChunkedConversion(digestSink);
    try {
      final response = await _client
          .send(http.Request('GET', Uri.parse(apkUrl)))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw UpdateException('Téléchargement refusé (HTTP ${response.statusCode}).');
      }
      final total = response.contentLength ?? info.apkSize ?? 0;
      var received = 0;
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call((received / total).clamp(0, 1).toDouble());
      }
      await sink.close();
      hasher.close();
    } catch (error) {
      await sink.close().catchError((_) {});
      if (await part.exists()) await part.delete();
      if (error is UpdateException) rethrow;
      throw const UpdateException('Téléchargement interrompu. Vérifie Internet et réessaie.');
    }
    if (digestSink.value.toString() != expected) {
      await part.delete();
      throw const UpdateException('Fichier corrompu (empreinte différente) : mise à jour annulée.');
    }
    if (await file.exists()) await file.delete();
    await part.rename(file.path);
    await _removeOtherDownloads(dir, file.path);
    return file.path;
  }

  /// Ouvre l’installateur Android sur un APK vérifié.
  Future<InstallOutcome> install(String path) async {
    try {
      final outcome = await _channel.invokeMethod<String>('installUpdate', {'path': path});
      return outcome == 'needs_permission' ? InstallOutcome.needsPermission : InstallOutcome.started;
    } on PlatformException catch (error) {
      throw UpdateException(error.message ?? 'Installation impossible.');
    }
  }

  Future<void> openUpdate(UpdateInfo info) async {
    final uri = Uri.parse(info.apkUrl ?? info.releaseUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  static Future<String> _sha256(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  static Future<void> _removeOtherDownloads(String dir, String keep) async {
    try {
      await for (final entry in Directory(dir).list()) {
        if (entry is File && entry.path != keep) await entry.delete();
      }
    } catch (error) {
      debugPrint('Old updates not removed: $error');
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
