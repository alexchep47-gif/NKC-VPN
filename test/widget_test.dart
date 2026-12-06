import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/main.dart';

void main() {
  testWidgets('NKC VPN app starts and shows Accueil',
      (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());
    await tester.pumpAndSettle();

    expect(find.text('NKC VPN'), findsWidgets);
    expect(find.text('Accueil'), findsOneWidget);
  });
}
