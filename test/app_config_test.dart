import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/config/app_config.dart';

void main() {
  group('AppConfig.normalizeApiBaseUrl', () {
    test('moves the deployed NKC API from implicit HTTPS 443 to 8443', () {
      expect(
        AppConfig.normalizeApiBaseUrl('https://nkcvpn.duckdns.org'),
        'https://nkcvpn.duckdns.org:8443',
      );
    });

    test('corrects an explicit default HTTPS port while keeping the path', () {
      expect(
        AppConfig.normalizeApiBaseUrl('https://nkcvpn.duckdns.org:443/'),
        'https://nkcvpn.duckdns.org:8443/',
      );
    });

    test('preserves the configured production port and custom hosts', () {
      expect(
        AppConfig.normalizeApiBaseUrl('https://nkcvpn.duckdns.org:8443'),
        'https://nkcvpn.duckdns.org:8443',
      );
      expect(
        AppConfig.normalizeApiBaseUrl('https://api.example.test'),
        'https://api.example.test',
      );
    });

    test('does not turn placeholders into a real endpoint', () {
      expect(
        AppConfig.normalizeApiBaseUrl('[À REMPLIR]'),
        '[À REMPLIR]',
      );
    });
  });
}
