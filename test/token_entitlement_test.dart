import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/domain/token_entitlement.dart';

void main() {
  test('demo entitlement is active',
      () {
    expect(demoEntitlement.status, TokenStatus.active);
    expect(demoEntitlement.remainingGb, greaterThan(0));
  });
}
