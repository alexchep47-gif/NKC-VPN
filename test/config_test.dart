import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/config/app_config.dart';

void main() {
  test('AppConfig defaults are production-ready',
      () {
    const config = AppConfig();
    expect(config.isComplete, isTrue);
    expect(config.canConnect, isTrue);
    expect(config.apiBaseUrl, contains('nkcvpn.duckdns.org'));
    expect(config.serverHost, isNotEmpty);
    expect(config.protocol, equals('wireguard'));
  });

  test('AppConfig reports missing when host is empty placeholder',
      () {
    const config = AppConfig(
      serverHost: '',
      serverPort: '',
      protocol: '',
      apiBaseUrl: '',
    );
    expect(config.isComplete, isFalse);
    expect(config.missingKeys, isNotEmpty);
    expect(config.canConnect, isFalse);
  });
}
