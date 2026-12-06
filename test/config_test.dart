import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/config/app_config.dart';

void main() {
  test('AppConfig reports missing keys when placeholders',
      () {
    const config = AppConfig();
    expect(config.isComplete, isFalse);
    expect(config.missingKeys, isNotEmpty);
    expect(config.canConnect, isFalse);
  });
}
