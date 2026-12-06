import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/screens/token_activation_page.dart';

void main() {
  testWidgets('TokenActivationPage builds',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: TokenActivationPage()),
    );
    expect(find.textContaining('Forfaits'), findsOneWidget);
  });
}
