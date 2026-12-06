enum TokenStatus { active, expired, invalid, quotaExhausted }

class TokenEntitlement {
  const TokenEntitlement({
    required this.token,
    required this.status,
    this.remainingGb = 0,
    this.totalGb = 0,
    this.expiresAt,
  });

  final String token;
  final TokenStatus status;
  final double remainingGb;
  final double totalGb;
  final DateTime? expiresAt;
}

final demoEntitlement = TokenEntitlement(
  token: 'NKC-DEMO',
  status: TokenStatus.active,
  remainingGb: 4.2,
  totalGb: 5,
  expiresAt: DateTime.now().add(const Duration(days: 2)),
);
