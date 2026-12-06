import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nkc_vpn/config/app_config.dart';
import 'package:nkc_vpn/main.dart';
import 'package:nkc_vpn/screens/token_activation_page.dart';

void main() {
  testWidgets('ouvre l’écran d’activation depuis l’accueil', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NkcVpnApp());

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activer mon token'));
    await tester.pumpAndSettle();

    expect(find.text('Entre ton token NKC VPN'), findsOneWidget);
    expect(find.text('Vérifier et activer'), findsOneWidget);
    expect(
      find.textContaining('Activation bloquée : serveur ou API non configuré.'),
      findsOneWidget,
    );
  });

  testWidgets('désactive l’activation sans serveur configuré', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: TokenActivationPage(config: AppConfig.generated()),
      ),
    );

    final activationButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Vérifier et activer'),
    );

    expect(activationButton.onPressed, isNull);
  });
}
