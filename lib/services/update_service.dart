import 'dart:convert';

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
  });

  final String latestVersion;
  final String currentVersion;
  final String releaseUrl;
  final String? apkUrl;
  final String notes;

  bool get isNewer => _cmp(latestVersion, currentVersion) > 0;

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

/// Vérifie les mises à jour sur les Releases GitHub (style OTA).
class UpdateService {
  static const String releasesApi =
      'https://api.github.com/repos/alexchep47-gif/NKC-VPN/releases/latest';

  Future<UpdateInfo?> check() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final res = await http.get(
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
      final assets = data['assets'] as List<dynamic>? ?? [];
      for (final a in assets) {
        final name = (a as Map)['name']?.toString() ?? '';
        final url = a['browser_download_url']?.toString();
        if (name.endsWith('.apk') && url != null) {
          apk = url;
          break;
        }
      }
      return UpdateInfo(
        latestVersion: tag.isEmpty ? info.version : tag,
        currentVersion: info.version,
        releaseUrl: htmlUrl,
        apkUrl: apk,
        notes: body,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> openUpdate(UpdateInfo info) async {
    final uri = Uri.parse(info.apkUrl ?? info.releaseUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
