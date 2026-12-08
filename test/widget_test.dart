import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nkc_vpn/main.dart';
import 'package:nkc_vpn/ui/forfaits_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'nkc_token': 'NKC-123456'});
  });

  testWidgets('NKC VPN app starts and shows Accueil',
      (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());
    // Token load + frames without hang
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('NKC VPN'), findsWidgets);
    expect(find.text('Accueil'), findsOneWidget);
    expect(find.text('Déconnecté'), findsWidgets);
    expect(find.textContaining('simulation'), findsNothing);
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
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('BEST SELLER 5 Go'), findsOneWidget);
    expect(find.text('5 Go'), findsOneWidget);
    expect(find.textContaining('Expire le'), findsOneWidget);
  });

  testWidgets('forfaits are loaded from the official price grid',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ForfaitsTab(token: 'NKC-TEST')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('TEST 1 Go OFFERT'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('NKC ILLIMITÉ'), findsOneWidget);
  });
}
