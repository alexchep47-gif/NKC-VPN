import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/plan.dart';

class PlanCatalogService {
  PlanCatalogService._();

  static final PlanCatalogService instance = PlanCatalogService._();

  Future<List<Plan>> loadPlans() async {
    final content = await rootBundle.loadString('assets/prices.json');
    final data = jsonDecode(content) as Map<String, dynamic>;
    final rawPlans = data['plans'] as List<dynamic>? ?? const [];
    return rawPlans
        .map((item) => Plan.fromJson(item as Map<String, dynamic>))
        .where((plan) => plan.id.isNotEmpty && plan.days > 0 && plan.priceFcfa >= 0)
        .toList(growable: false);
  }
}
