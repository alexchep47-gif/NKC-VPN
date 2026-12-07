import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import 'plan_confirm.dart';

class ForfaitsTab extends StatefulWidget {
  const ForfaitsTab({super.key, required this.token});
  final String token;

  @override
  State<ForfaitsTab> createState() => _ForfaitsTabState();
}

class _ForfaitsTabState extends State<ForfaitsTab> {
  late Future<List<_PricePlan>> _plansFuture;

  @override
  void initState() {
    super.initState();
    _plansFuture = _loadPlans();
  }

  Future<List<_PricePlan>> _loadPlans() async {
    final content = await rootBundle.loadString('assets/prices.json');
    final data = jsonDecode(content) as Map<String, dynamic>;
    final rawPlans = data['plans'] as List<dynamic>? ?? const [];
    final plans = rawPlans
        .map((item) => _PricePlan.fromJson(item as Map<String, dynamic>))
        .toList();
    // BEST SELLER en premier (Von Restorff / Hick)
    plans.sort((a, b) {
      final aBest = (a.badge ?? '').toUpperCase().contains('BEST');
      final bBest = (b.badge ?? '').toUpperCase().contains('BEST');
      if (aBest && !bBest) return -1;
      if (!aBest && bBest) return 1;
      return 0;
    });
    return plans;
  }

  void _retry() {
    setState(() => _plansFuture = _loadPlans());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Forfaits',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: FutureBuilder<List<_PricePlan>>(
        future: _plansFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator(color: kGreen));
          }
          if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Les forfaits ne sont pas disponibles pour le moment.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _retry,
                      child: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            );
          }

          final plans = snapshot.data!;
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: plans.length,
            itemBuilder: (context, i) {
              final plan = plans[i];
              final isBest =
                  (plan.badge ?? '').toUpperCase().contains('BEST');
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                elevation: isBest ? 4 : 2,
                child: ListTile(
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          plan.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: titleColor,
                          ),
                        ),
                      ),
                      if (plan.badge != null && plan.badge!.isNotEmpty)
                        Container(
                          constraints: const BoxConstraints(maxWidth: 130),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: kGreen.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            plan.badge!,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: const TextStyle(
                              color: kGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    '${plan.gbLabel} • ${plan.durationLabel} • ${plan.priceLabel}',
                    style: TextStyle(color: isDark ? kMutedDark : kMuted),
                  ),
                  trailing: Icon(Icons.chevron_right, color: titleColor),
                  onTap: () => showPlanConfirm(
                    context,
                    plan.name,
                    plan.priceLabel,
                    plan.durationLabel,
                    widget.token,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PricePlan {
  const _PricePlan({
    required this.name,
    required this.gb,
    required this.days,
    required this.priceFcfa,
    required this.badge,
  });

  factory _PricePlan.fromJson(Map<String, dynamic> json) {
    return _PricePlan(
      name: json['name'] as String? ?? 'Forfait NKC VPN',
      gb: (json['gb'] as num?)?.toDouble() ?? 0,
      days: (json['days'] as num?)?.toInt() ?? 0,
      priceFcfa: (json['price_fcfa'] as num?)?.toInt() ?? 0,
      badge: json['badge'] as String?,
    );
  }

  final String name;
  final double gb;
  final int days;
  final int priceFcfa;
  final String? badge;

  String get durationLabel => days == 1 ? '1 jour' : '$days jours';

  String get gbLabel =>
      gb == gb.roundToDouble() ? '${gb.toInt()} Go' : '$gb Go';

  String get priceLabel {
    if (priceFcfa == 0) return 'Gratuit';
    final digits = priceFcfa.toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]} ',
    );
    return '$grouped F';
  }
}
