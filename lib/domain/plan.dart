class NkcPlan {
  const NkcPlan({
    required this.name,
    required this.quotaGb,
    required this.durationDays,
    required this.priceFcfa,
  });

  final String name;
  final double quotaGb;
  final int durationDays;
  final int priceFcfa;
}

class Quota {
  const Quota({required this.totalGb, required this.remainingGb});

  final double totalGb;
  final double remainingGb;

  double get usedGb => (totalGb - remainingGb).clamp(0, totalGb).toDouble();

  double get remainingRatio {
    if (totalGb <= 0) {
      return 0;
    }
    return (remainingGb / totalGb).clamp(0, 1).toDouble();
  }

  bool get isExhausted => remainingGb <= 0;
}
