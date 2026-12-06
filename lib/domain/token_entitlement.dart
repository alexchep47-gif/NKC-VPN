import 'plan.dart';

enum TokenStatus { active, expired, invalid, quotaExhausted }

class NkcToken {
  const NkcToken({required this.value, required this.isValid});

  final String value;
  final bool isValid;
}

class TokenEntitlement {
  const TokenEntitlement({
    required this.token,
    required this.plan,
    required this.quota,
    required this.expiresAt,
  });

  final NkcToken token;
  final NkcPlan plan;
  final Quota quota;
  final DateTime expiresAt;

  TokenStatus statusAt(DateTime now) {
    if (!token.isValid) {
      return TokenStatus.invalid;
    }
    if (!expiresAt.isAfter(now)) {
      return TokenStatus.expired;
    }
    if (quota.isExhausted) {
      return TokenStatus.quotaExhausted;
    }
    return TokenStatus.active;
  }

  TokenStatus get status => statusAt(DateTime.now());

  bool canConnectAt(DateTime now) => statusAt(now) == TokenStatus.active;

  bool get canConnect => canConnectAt(DateTime.now());
}

final demoExpiration = DateTime.utc(2099, 1, 1);

final demoEntitlement = TokenEntitlement(
  token: NkcToken(value: 'NKC-DEMO-XXXX-XXXX', isValid: true),
  plan: NkcPlan(
    name: 'Forfait découverte',
    quotaGb: 10,
    durationDays: 30,
    priceFcfa: 0,
  ),
  quota: Quota(totalGb: 10, remainingGb: 5),
  expiresAt: demoExpiration,
);
