import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';

class TokenActivationPage extends StatefulWidget {
  const TokenActivationPage({required this.config, super.key});

  final AppConfig config;

  @override
  State<TokenActivationPage> createState() => _TokenActivationPageState();
}

class _TokenActivationPageState extends State<TokenActivationPage> {
  final tokenController = TextEditingController();

  @override
  void dispose() {
    tokenController.dispose();
    super.dispose();
  }

  bool get canSubmit =>
      widget.config.canConnect && tokenController.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Activer un token')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Text(
              'Entre ton token NKC VPN',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Le token doit venir de NKC VPN. Il sera vérifié par le serveur.',
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: tokenController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Token',
                hintText: 'NKC-XXXX-XXXX-XXXX',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: canSubmit ? _showPendingApiMessage : null,
              icon: const Icon(Icons.verified_outlined),
              label: const Text('Vérifier et activer'),
            ),
            const SizedBox(height: 20),
            if (!widget.config.canConnect)
              Card(
                elevation: 0,
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Activation bloquée : serveur ou API non configuré. '
                    'Remplis ton .env',
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showPendingApiMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Activation réelle disponible après branchement de l’API.',
        ),
      ),
    );
  }
}
