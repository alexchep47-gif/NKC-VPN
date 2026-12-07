import 'package:flutter_test/flutter_test.dart';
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
}
