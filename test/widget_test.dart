import 'package:flutter/services.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nkc_vpn/main.dart';
import 'package:nkc_vpn/services/nkc_api_client.dart';
import 'package:nkc_vpn/ui/forfaits_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _configureApi({required bool activePlan}) {
  final entitlement = <String, dynamic>{
    'status': activePlan ? 'active' : 'unactivated',
    'remainingGb': activePlan ? 5.0 : 0.0,
    'totalGb': activePlan ? 5.0 : 0.0,
    'usedGb': 0.0,
    'planName': activePlan ? 'BEST SELLER 5 Go' : null,
    'bandwidthMbps': activePlan ? 10 : null,
    'expiresAt': activePlan ? '2026-12-31T23:59:59Z' : null,
    'unlimited': false,
    'tokenFingerprint': 'NKC-12…3456',
  };
  final client = MockClient((request) async {
    final body = request.url.path == '/v1/session'
        ? {'accessToken': 'test-session', 'entitlement': entitlement}
        : {'entitlement': entitlement};
    return http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
  ClientSessionService.instance.useApiForTesting(
    NkcApiClient(baseUrl: 'https://nkc.test', client: client),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'nkc_token': 'NKC-123456'});
    _configureApi(activePlan: false);
    // Le côté Android ne tourne pas ici : il répond « rien » comme sur un
    // appareil sans ANDROID_ID ni réseau connu.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nkc.vpn/permissions'), (_) async => null);
  });

  testWidgets('NKC VPN app starts and shows Accueil',
      (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());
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

  testWidgets('an active server entitlement appears on the client home screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'nkc_token': 'NKC-123456'});
    _configureApi(activePlan: true);
    await tester.pumpWidget(const NkcVpnApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('BEST SELLER 5'), findsWidgets);
    expect(find.textContaining('Expire'), findsOneWidget);
  });

  testWidgets('forfaits are loaded from the official price grid',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ForfaitsTab(token: 'NKC-TEST')),
    );
    await tester.pumpAndSettle();

    expect(find.text('TEST 1 Go OFFERT'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('NKC ILLIMITÉ'), findsOneWidget);
  });
}
