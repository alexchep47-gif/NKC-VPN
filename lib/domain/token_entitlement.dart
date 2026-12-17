enum TokenStatus {
  active,
  /// Données épuisées : toujours connecté, à vitesse réduite.
  throttled,
  expired,
  invalid,
  quotaExhausted,
  unactivated,
  revoked,
  inactive,
}

class TokenEntitlement {
  const TokenEntitlement({
    required this.token,
    required this.status,
    this.remainingGb = 0,
    this.totalGb = 0,
    this.usedGb = 0,
    this.planName,
    this.bandwidthMbps,
    this.expiresAt,
    this.unlimited = false,
    this.tokenFingerprint,
  });

  final String token;
  final TokenStatus status;
  final double remainingGb;
  final double totalGb;
  final double usedGb;
  final String? planName;
  final double? bandwidthMbps;
  final DateTime? expiresAt;
  final bool unlimited;
  final String? tokenFingerprint;

  bool get isActive => status == TokenStatus.active || status == TokenStatus.throttled;

  factory TokenEntitlement.fromApi(
    String token,
    Map<String, dynamic> json,
  ) {
    final statusName = json['status'] as String? ?? 'invalid';
    final status = switch (statusName) {
      'active' => TokenStatus.active,
      'throttled' => TokenStatus.throttled,
      'expired' => TokenStatus.expired,
      'quota_exhausted' => TokenStatus.quotaExhausted,
      'unactivated' => TokenStatus.unactivated,
      'revoked' => TokenStatus.revoked,
      'inactive' => TokenStatus.inactive,
      _ => TokenStatus.invalid,
    };
    return TokenEntitlement(
      token: token,
      status: status,
      remainingGb: (json['remainingGb'] as num?)?.toDouble() ?? 0,
      totalGb: (json['totalGb'] as num?)?.toDouble() ?? 0,
      usedGb: (json['usedGb'] as num?)?.toDouble() ?? 0,
      planName: json['planName'] as String?,
      bandwidthMbps: (json['bandwidthMbps'] as num?)?.toDouble(),
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      unlimited: json['unlimited'] as bool? ?? false,
      tokenFingerprint: json['tokenFingerprint'] as String?,
    );
  }
}
