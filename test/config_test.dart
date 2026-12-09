import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/config/app_config.dart';

void main() {
  test('AppConfig uses the public API base URL without embedded credentials',
      () {
    const config = AppConfig();

    expect(config.isComplete, isTrue);
    expect(config.missingKeys, isEmpty);
    expect(config.canConnect, isTrue);
    expect(config.apiBaseUrl, 'https://nkcvpn.duckdns.org:2053/panel/');
  });

  test('AppConfig reports a missing API URL', () {
    const config = AppConfig(apiBaseUrl: '');

    expect(config.isComplete, isFalse);
    expect(config.missingKeys, contains('NKC_API_BASE_URL'));
    expect(config.canConnect, isFalse);
  });
}
