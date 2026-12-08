import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nkc_vpn/services/settings_store.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStore.instance.load();
  });

  test('a filleul can save a sponsor code without claiming the bonus', () async {
    final store = SettingsStore.instance;

    expect(
      await store.saveSponsorCode('NKC-SPONSOR', ownToken: 'NKC-FILLEUL'),
      isTrue,
    );
    expect(store.sponsorCode, 'NKC-SPONSOR');
    expect(store.sponsorCodeSaved, isTrue);
    expect(store.bonusClaimed, isFalse);
  });

  test('a user cannot use their own token as sponsor code', () async {
    final store = SettingsStore.instance;

    expect(
      await store.saveSponsorCode('nkc-own', ownToken: 'NKC-OWN'),
      isFalse,
    );
    expect(store.sponsorCodeSaved, isFalse);
  });

  test('bonus is only claimable after five validated referrals', () async {
    final store = SettingsStore.instance;
    for (var i = 0; i < 5; i++) {
      await store.recordReferral();
    }

    expect(store.referralCount, 5);
    expect(store.referralBonusReady, isTrue);
    expect(store.bonusClaimed, isFalse);

    await store.claimBonus();
    expect(store.bonusClaimed, isTrue);
    expect(store.referralBonusReady, isFalse);
  });
}
