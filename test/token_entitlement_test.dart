import 'package:flutter_test/flutter_test.dart';

import 'package:nkc_vpn/domain/plan.dart';
import 'package:nkc_vpn/domain/token_entitlement.dart';

void main() {
  final referenceTime = DateTime.utc(2026, 12, 6);
  final plan = NkcPlan(
    name: 'Test',
    quotaGb: 10,
    durationDays: 30,
    priceFcfa: 1000,
  );

  TokenEntitlement entitlement({
    bool valid = true,
    double remainingGb = 5,
    DateTime? expiresAt,
  }) {
    return TokenEntitlement(
      token: NkcToken(value: 'NKC-TEST-0001', isValid: valid),
      plan: plan,
      quota: Quota(totalGb: 10, remainingGb: remainingGb),
      expiresAt: expiresAt ?? DateTime.utc(2027, 1, 1),
    );
  }

  test('retourne actif pour un token valide avec quota et expiration', () {
    expect(entitlement().statusAt(referenceTime), TokenStatus.active);
    expect(entitlement().canConnectAt(referenceTime), isTrue);
  });

  test('retourne invalide quand le token est refusé', () {
    expect(
      entitlement(valid: false).statusAt(referenceTime),
      TokenStatus.invalid,
    );
    expect(entitlement(valid: false).canConnectAt(referenceTime), isFalse);
  });

  test('retourne expiré avant de considérer le quota', () {
    expect(
      entitlement(
        remainingGb: 0,
        expiresAt: DateTime.utc(2026, 12, 5),
      ).statusAt(referenceTime),
      TokenStatus.expired,
    );
  });

  test('retourne quota épuisé quand la date est encore valide', () {
    expect(
      entitlement(remainingGb: 0).statusAt(referenceTime),
      TokenStatus.quotaExhausted,
    );
    expect(entitlement(remainingGb: 0).canConnectAt(referenceTime), isFalse);
  });

  test('calcule le quota utilisé et le ratio restant', () {
    const quota = Quota(totalGb: 10, remainingGb: 2.5);

    expect(quota.usedGb, 7.5);
    expect(quota.remainingRatio, 0.25);
    expect(quota.isExhausted, isFalse);
  });
}
