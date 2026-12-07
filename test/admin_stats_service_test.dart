import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/admin_stats_service.dart';

void main() {
  group('AdminStatsService.isAdminCode', () {
    test('rejects previous, malformed, and empty codes', () {
      expect(AdminStatsService.isAdminCode('CROISSANT'), isFalse);
      expect(AdminStatsService.isAdminCode('DECROISSANT'), isFalse);
      expect(AdminStatsService.isAdminCode('NKC-INVALID-NKX'), isFalse);
      expect(AdminStatsService.isAdminCode(''), isFalse);
    });
  });
}
