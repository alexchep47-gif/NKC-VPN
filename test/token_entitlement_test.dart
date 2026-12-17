import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/domain/token_entitlement.dart';

void main() {
  test('parses active entitlement and quota values from the server', () {
    final entitlement = TokenEntitlement.fromApi('NKC-AAAA-BBBB-CCCC-DDDD-EEEE', {
      'status': 'active',
      'remainingGb': 3.25,
      'totalGb': 5,
      'usedGb': 1.75,
      'planName': 'BEST SELLER 5',
      'bandwidthMbps': 10,
      'expiresAt': '2026-12-31T23:59:59Z',
      'unlimited': false,
      'tokenFingerprint': 'NKC-AA…EEEE',
    });

    expect(entitlement.status, TokenStatus.active);
    expect(entitlement.isActive, isTrue);
    expect(entitlement.remainingGb, 3.25);
    expect(entitlement.totalGb, 5);
    expect(entitlement.usedGb, 1.75);
    expect(entitlement.planName, 'BEST SELLER 5');
    expect(entitlement.bandwidthMbps, 10);
    expect(entitlement.expiresAt, DateTime.utc(2026, 12, 31, 23, 59, 59));
    expect(entitlement.tokenFingerprint, 'NKC-AA…EEEE');
  });

  test('maps server statuses without inventing a local demo plan', () {
    for (final entry in <String, TokenStatus>{
      'expired': TokenStatus.expired,
      'quota_exhausted': TokenStatus.quotaExhausted,
      'unactivated': TokenStatus.unactivated,
      'revoked': TokenStatus.revoked,
      'inactive': TokenStatus.inactive,
    }.entries) {
      expect(
        TokenEntitlement.fromApi('token', {'status': entry.key}).status,
        entry.value,
      );
    }
  });

  test('a slowed-down account is still connected', () {
    final entitlement = TokenEntitlement.fromApi('token', {'status': 'throttled'});
    expect(entitlement.status, TokenStatus.throttled);
    expect(entitlement.isActive, isTrue);
    expect(TokenEntitlement.fromApi('token', {'status': 'quota_exhausted'}).isActive, isFalse);
  });

  test('defaults missing and unknown API fields safely', () {
    final entitlement = TokenEntitlement.fromApi('token', {
      'status': 'future_status',
      'expiresAt': 'invalid-date',
    });

    expect(entitlement.status, TokenStatus.invalid);
    expect(entitlement.isActive, isFalse);
    expect(entitlement.remainingGb, 0);
    expect(entitlement.usedGb, 0);
    expect(entitlement.totalGb, 0);
    expect(entitlement.expiresAt, isNull);
  });
}
