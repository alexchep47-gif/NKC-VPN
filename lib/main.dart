import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'domain/token_entitlement.dart';
import 'screens/token_activation_page.dart';

void main() {
  runApp(const NkcVpnApp());
}

class NkcVpnApp extends StatelessWidget {
  const NkcVpnApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF0B6E69);
    const backgroundColor = Color(0xFFF4F7F5);

    return MaterialApp(
      title: 'NKC VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryColor,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: backgroundColor,
        useMaterial3: true,
      ),
      home: const NkcHomePage(),
    );
  }
}

class NkcHomePage extends StatefulWidget {
  const NkcHomePage({super.key});

  @override
  State<NkcHomePage> createState() => _NkcHomePageState();
}

class _NkcHomePageState extends State<NkcHomePage> {
  final config = const AppConfig.generated();
  bool demoMode = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isConfigured = config.isComplete;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NKC VPN'),
        centerTitle: false,
        backgroundColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Text(
              demoMode ? 'Mode démo NKC VPN' : 'Ton accès, en un geste.',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              demoMode
                  ? 'Voici l’expérience de l’application sans connexion réelle.'
                  : 'Active ton token NKC VPN pour consulter ton forfait et te connecter.',
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            if (!isConfigured && !demoMode) ...[
              _IncompleteConfigCard(
                missingKeys: config.missingKeys,
                colors: colors,
              ),
              const SizedBox(height: 16),
              Text(
                'Connexion bloquée : serveur non configuré. Remplis ton .env',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (demoMode) ...[
              const _DemoPlanCard(),
              const SizedBox(height: 12),
              const _ConnectionCard(),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TokenActivationPage(config: config),
                ),
              ),
              icon: Icon(isConfigured ? Icons.login : Icons.lock_outline),
              label: const Text('Activer mon token'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: demoMode
                  ? null
                  : () => setState(() {
                      demoMode = true;
                    }),
              child: Text(
                demoMode ? 'Mode démo actif' : 'Continuer en mode démo',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IncompleteConfigCard extends StatelessWidget {
  const _IncompleteConfigCard({
    required this.missingKeys,
    required this.colors,
  });

  final List<String> missingKeys;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.settings_outlined, size: 32, color: colors.primary),
            const SizedBox(height: 16),
            Text(
              'Configuration incomplète',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text('Il manque :', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            ...missingKeys.map(
              (key) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $key'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoPlanCard extends StatelessWidget {
  const _DemoPlanCard();

  @override
  Widget build(BuildContext context) {
    final entitlement = demoEntitlement;

    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Chip(label: Text('DÉMO')),
            const SizedBox(height: 12),
            Text(
              entitlement.plan.name,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Text('Token : ${entitlement.token.value}'),
            Text('Statut : ${_statusLabel(entitlement.status)}'),
            Text(
              'Quota restant : ${_formatGb(entitlement.quota.remainingGb)} Go / '
              '${_formatGb(entitlement.quota.totalGb)} Go',
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: entitlement.quota.remainingRatio),
            const SizedBox(height: 8),
            Text('Expiration : ${_formatDate(entitlement.expiresAt)}'),
            const SizedBox(height: 12),
            Text(
              'Aucune connexion réelle n’est effectuée en mode démo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.radio_button_unchecked, color: colors.outline),
                const SizedBox(width: 8),
                Text(
                  'Déconnecté',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'La connexion réelle sera disponible après configuration du serveur.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: null,
              icon: const Icon(Icons.lock_outline),
              label: const Text('Se connecter'),
            ),
          ],
        ),
      ),
    );
  }
}

String _statusLabel(TokenStatus status) => switch (status) {
  TokenStatus.active => 'Actif (démo)',
  TokenStatus.expired => 'Expiré',
  TokenStatus.invalid => 'Invalide',
  TokenStatus.quotaExhausted => 'Quota épuisé',
};

String _formatGb(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/'
    '${value.year}';
