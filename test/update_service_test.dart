import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nkc_vpn/services/update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('nkc.vpn/updates-test');
  late Directory dir;
  final apk = utf8.encode('PK fake apk bytes for the OTA test');
  final digest = sha256.convert(apk).toString();
  final installed = <String>[];
  String installAnswer = 'started';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nkc-updates');
    installed.clear();
    installAnswer = 'started';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'updateDirectory') return dir.path;
      if (call.method == 'installUpdate') {
        installed.add((call.arguments as Map)['path'] as String);
        return installAnswer;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await dir.delete(recursive: true);
  });

  Map<String, dynamic> release({bool withChecksum = true}) => {
        'tag_name': 'v3.3.0',
        'html_url': 'https://github.com/x/y/releases/tag/v3.3.0',
        'assets': [
          {'name': 'NKC-VPN-v3.3.0.apk', 'browser_download_url': 'https://dl.test/app.apk', 'size': apk.length},
          if (withChecksum)
            {'name': 'NKC-VPN-v3.3.0.apk.sha256', 'browser_download_url': 'https://dl.test/app.apk.sha256'},
        ],
      };

  UpdateService service({String checksum = '', bool withChecksum = true}) {
    final client = MockClient((request) async {
      return switch (request.url.toString()) {
        UpdateService.releasesApi => http.Response(jsonEncode(release(withChecksum: withChecksum)), 200),
        'https://dl.test/app.apk.sha256' => http.Response('${checksum.isEmpty ? digest : checksum}  NKC-VPN-v3.3.0.apk\n', 200),
        'https://dl.test/app.apk' => http.Response.bytes(apk, 200),
        _ => http.Response('', 404),
      };
    });
    return UpdateService(client: client, channel: channel, currentVersion: () async => '3.2.0');
  }

  test('finds the newer release with its APK and checksum', () async {
    final info = await service().check();
    expect(info, isNotNull);
    expect(info!.isNewer, isTrue);
    expect(info.canInstallInApp, isTrue);
  });

  test('downloads, verifies the SHA-256 and hands the file to the installer', () async {
    final updates = service();
    final info = (await updates.check())!;
    final progress = <double>[];
    final path = await updates.download(info, onProgress: progress.add);
    expect(await File(path).readAsBytes(), apk);
    expect(progress.last, 1.0);
    expect(await updates.install(path), InstallOutcome.started);
    expect(installed, [path]);
    installAnswer = 'needs_permission';
    expect(await updates.install(path), InstallOutcome.needsPermission);
  });

  test('a file that does not match the published checksum is refused and deleted', () async {
    final updates = service(checksum: 'a' * 64);
    final info = (await updates.check())!;
    await expectLater(updates.download(info), throwsA(isA<UpdateException>()));
    expect(dir.listSync(), isEmpty);
    expect(installed, isEmpty);
  });

  test('a release without checksum is not installed from the app', () async {
    final updates = service(withChecksum: false);
    final info = (await updates.check())!;
    expect(info.canInstallInApp, isFalse);
    await expectLater(updates.download(info), throwsA(isA<UpdateException>()));
  });
}
