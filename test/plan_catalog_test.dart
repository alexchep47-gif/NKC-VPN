import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/plan_catalog_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restores daily, weekly and monthly offers from the shared catalog', () async {
    final plans = await PlanCatalogService.instance.loadPlans();
    final byId = {for (final plan in plans) plan.id: plan};

    expect(byId['flash_1go']?.days, 1);
    expect(byId['flash_1go']?.priceFcfa, 100);
    expect(byId['flash_3go']?.days, 3);
    expect(byId['semaine_5go']?.days, 7);
    expect(byId['semaine_10go']?.days, 7);
    expect(byId['best_seller_5go']?.days, 30);
    expect(byId['illimite_30j']?.unlimited, isTrue);
    expect(byId.length, plans.length);
  });
}
