import '../l10n/app_strings.dart';

class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.gb,
    required this.days,
    required this.priceFcfa,
    this.badge,
    this.unlimited = false,
    this.featured = false,
  });

  factory Plan.fromJson(Map<String, dynamic> json) {
    return Plan(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'NKC VPN',
      gb: (json['gb'] as num?)?.toDouble() ?? 0,
      days: (json['days'] as num?)?.toInt() ?? 0,
      priceFcfa: (json['price_fcfa'] as num?)?.toInt() ?? 0,
      badge: json['badge'] as String?,
      unlimited: json['unlimited'] as bool? ?? false,
      featured: json['featured'] as bool? ?? false,
    );
  }

  final String id;
  final String name;
  final double gb;
  final int days;
  final int priceFcfa;
  final String? badge;
  final bool unlimited;
  final bool featured;

  String get displayName {
    if (unlimited) return S.isEn ? 'NKC UNLIMITED' : 'NKC ILLIMITÉ';
    return name;
  }

  String get durationLabel => S.day(days);
  String get gbLabel => S.formatGb(gb, unlimited: unlimited);

  String get priceLabel {
    if (priceFcfa == 0) return S.free;
    final digits = priceFcfa.toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]} ',
    );
    return '$grouped F';
  }
}
