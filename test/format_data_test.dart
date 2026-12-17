import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/l10n/app_strings.dart';
import 'package:nkc_vpn/services/settings_store.dart';

void main() {
  tearDown(() => SettingsStore.instance.language = 'fr');

  test('la consommation se voit dès les premiers mégaoctets', () {
    SettingsStore.instance.language = 'fr';
    expect(S.formatGb(5), '5 Go');
    expect(S.formatGb(4.98), '4,98 Go');
    expect(S.formatGb(4.9), '4,9 Go');
    expect(S.formatGb(10.004), '10 Go');
    expect(S.formatGb(0.13), '133 Mo');
    expect(S.formatGb(0), '0 Go');
    expect(S.formatGb(600), S.unlimited);
    expect(S.formatGb(5, unlimited: true), S.unlimited);
  });

  test('anglais : point décimal et MB', () {
    SettingsStore.instance.language = 'en';
    expect(S.formatGb(4.98), '4.98 GB');
    expect(S.formatGb(0.5), '512 MB');
  });
}
