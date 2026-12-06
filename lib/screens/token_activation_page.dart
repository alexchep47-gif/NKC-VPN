import 'package:material_ui/material_ui.dart';

/// Ancienne page conservée pour compatibilité des tests.
/// Le parcours d’achat V2.1 est intégré dans ForfaitsTab.
class TokenActivationPage extends StatelessWidget {
  const TokenActivationPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Activation')),
      body: const Center(
        child: Text('Utilise l’onglet Forfaits pour activer un forfait via WhatsApp.'),
      ),
    );
  }
}
