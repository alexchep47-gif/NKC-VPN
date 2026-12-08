import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'nkc_token': 'NKC-123456'});
  });

  testWidgets('NKC VPN app builds without crashing',
      (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());
    await tester.pump();
    // Bootstrap is async (keypair + network). Just ensure the tree mounts.
    expect(find.byType(NkcVpnApp), findsOneWidget);
  });

  testWidgets('new tokens use the secure alphanumeric format',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NkcVpnApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('nkc_token');
    expect(token, matches(RegExp(r'^NKC-[A-Z0-9]{4}(-[A-Z0-9]{4}){5}$')));
  });

  test('official price grid contains the supported plans', () async {
    final prices = await File('assets/prices.json').readAsString();
    expect(prices, contains('BEST SELLER 5 Go'));
    expect(prices, contains('ESSENTIEL 10 Go'));
    expect(prices, contains('PREMIUM 20 Go'));
    expect(prices, contains('ILLIMIT'));
    expect(prices, isNot(contains('TEST 1 Go OFFERT')));
  });
}
