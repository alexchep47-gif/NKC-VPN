import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nkc_vpn/main.dart';

void main() {
  testWidgets('affiche la configuration incomplète', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NkcVpnApp());

    expect(find.text('NKC VPN'), findsOneWidget);
    expect(find.text('Configuration incomplète'), findsOneWidget);
    expect(find.textContaining('NKC_SERVER_HOST'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Connexion bloquée : serveur non configuré.'),
      findsOneWidget,
    );
    expect(find.text('Continuer en mode démo'), findsOneWidget);
  });

  testWidgets('permet de continuer en mode démo', (WidgetTester tester) async {
    await tester.pumpWidget(const NkcVpnApp());

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer en mode démo'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tester.pumpAndSettle();

    expect(find.text('Mode démo NKC VPN'), findsOneWidget);
    expect(find.text('Forfait découverte'), findsOneWidget);
    expect(
      find.text('Aucune connexion réelle n’est effectuée en mode démo.'),
      findsOneWidget,
    );
  });
}
