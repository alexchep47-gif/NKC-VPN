import 'package:flutter_test/flutter_test.dart';

import 'package:nkc_vpn/config/app_config.dart';

void main() {
  test('détecte toutes les clés absentes ou placeholder', () {
    const config = AppConfig({
      'NKC_SERVER_HOST': '[À REMPLIR — IP OU DOMAINE]',
      'NKC_SERVER_PORT': '',
    });

    expect(config.isComplete, isFalse);
    expect(config.missingKeys, contains('NKC_SERVER_HOST'));
    expect(config.missingKeys, contains('NKC_API_KEY'));
    expect(config.canConnect, isFalse);
  });

  test('accepte une configuration complète et connectable', () {
    final values = <String, String>{
      for (final key in requiredConfigKeys) key: 'valeur-$key',
    };

    const serverKeys = [
      'NKC_SERVER_HOST',
      'NKC_SERVER_PORT',
      'NKC_PROTOCOL',
      'NKC_API_BASE_URL',
      'NKC_API_KEY',
    ];
    for (final key in serverKeys) {
      values[key] = 'configured';
    }

    final config = AppConfig(values);
    expect(config.isComplete, isTrue);
    expect(config.canConnect, isTrue);
    expect(config.missingKeys, isEmpty);
  });
}
