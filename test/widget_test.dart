import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nkc_vpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'nkc_token': 'NKC-123456'});
  });

  testWidgets('NKC VPN app starts and shows Accueil',
      (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());
    // Bootstrap (keypair + register + status) may take a few frames
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // Logo / title or bottom nav must appear
    expect(find.text('NKC VPN'), findsWidgets);
    // French labels by default
    expect(
      find.text('Accueil').evaluate().isNotEmpty ||
          find.text('Home').evaluate().isNotEmpty,
      isTrue,
    );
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

  testWidgets('an activated plan appears on the client home screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'nkc_token': 'NKC-123456',
      'nkc_has_plan': true,
      'nkc_plan_name': 'BEST SELLER 5 Go',
      'nkc_remaining_gb': 5.0,
      'nkc_used_gb': 0.0,
      'nkc_total_gb': 5.0,
      'nkc_expires_at': '11/12/2026',
    });
    await tester.pumpWidget(const NkcVpnApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(find.textContaining('BEST SELLER'), findsWidgets);
    expect(find.textContaining('5'), findsWidgets);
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
