import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NkcVpnApp());
}

// ─── Couleurs NKC V2.1 ───────────────────────────────────────────────────────
const Color kGreen = Color(0xFF00A86B);
const Color kNightBlue = Color(0xFF0A1F44);
const Color kBg = Color(0xFFF5F7FA);
const Color kCard = Colors.white;
const Color kMuted = Color(0xFF6B7280);

class NkcVpnApp extends StatelessWidget {
  const NkcVpnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NKC VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kGreen,
          primary: kGreen,
          secondary: kNightBlue,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(
          backgroundColor: kBg,
          foregroundColor: kNightBlue,
          elevation: 0,
          centerTitle: false,
        ),
        cardTheme: CardTheme(
          color: kCard,
          elevation: 2,
          shadowColor: Colors.black12,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: kGreen,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),
      ),
      home: const MainShell(),
    );
  }
}

// ─── Shell avec 3 onglets ────────────────────────────────────────────────────
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  String? _token;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadToken();
  }

  Future<void> _loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    var token = prefs.getString('nkc_token');
    if (token == null || token.isEmpty) {
      final rnd = Random.secure();
      final code = List.generate(6, (_) => rnd.nextInt(10)).join();
      token = 'NKC-$code';
      await prefs.setString('nkc_token', token);
    }
    if (mounted) {
      setState(() {
        _token = token;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: kGreen)),
      );
    }

    final pages = [
      HomeTab(token: _token!),
      ForfaitsTab(token: _token!),
      PartageTab(token: _token!),
    ];

    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        backgroundColor: kCard,
        indicatorColor: kGreen.withValues(alpha: 0.15),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: kGreen),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_offer_outlined),
            selectedIcon: Icon(Icons.local_offer, color: kGreen),
            label: 'Forfaits',
          ),
          NavigationDestination(
            icon: Icon(Icons.share_outlined),
            selectedIcon: Icon(Icons.share, color: kGreen),
            label: 'Partage',
          ),
        ],
      ),
    );
  }
}

// ─── Helpers contacts ────────────────────────────────────────────────────────
const String kAdmin1 = '237698877771';
const String kAdmin2 = '237679682272';
const String kChannel = 'https://whatsapp.com/channel/0029VbEAT2y2Jl88nIN97r3H';

Future<void> openWhatsApp(String number, {String? text}) async {
  final uri = text != null && text.isNotEmpty
      ? Uri.parse('https://wa.me/$number?text=${Uri.encodeComponent(text)}')
      : Uri.parse('https://wa.me/$number');
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

Future<void> openChannel() async {
  final uri = Uri.parse(kChannel);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

// ─── Accueil ─────────────────────────────────────────────────────────────────
class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.token});
  final String token;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool connected = false;
  // Demo values — real values come from server later
  double remainingGb = 0;
  double usedGb = 0;
  String? expiresAt;
  bool hasActivePlan = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text(
              'NKC VPN',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: kNightBlue,
                fontSize: 20,
              ),
            ),
            const SizedBox(width: 10),
            _StatusPill(connected: connected),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline, color: kNightBlue),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: widget.token)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Grande carte Go restants
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasActivePlan ? 'Go restants' : 'Aucun forfait actif',
                    style: TextStyle(color: kMuted, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasActivePlan ? '${remainingGb.toStringAsFixed(1)} Go' : '—',
                    style: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      color: kNightBlue,
                    ),
                  ),
                  if (hasActivePlan) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: remainingGb / (remainingGb + usedGb).clamp(0.01, 999),
                        minHeight: 8,
                        backgroundColor: Colors.grey.shade200,
                        color: kGreen,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      expiresAt != null ? 'Expire le $expiresAt' : '',
                      style: TextStyle(color: kMuted, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        // Switch to Forfaits tab via parent would be better;
                        // for now open Forfaits as full page or just message.
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Ouvre l’onglet Forfaits pour recharger')),
                        );
                      },
                      child: const Text('Recharger'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Boutons Partager / Chaîne
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Share.share(
                    'Salut ! Teste NKC VPN, 1 Go GRATUIT 24h pour tester. Mon code : ${widget.token}. Mets mon code quand tu t’inscris. Chaîne NKC VPN : $kChannel',
                  ),
                  icon: const Icon(Icons.share),
                  label: const Text('Partager ma connexion'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kNightBlue,
                    side: const BorderSide(color: kNightBlue),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: openChannel,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('Rejoindre la chaîne NKC VPN'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kGreen,
                side: const BorderSide(color: kGreen),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 20),
          // 3 forfaits mis en avant
          const Text(
            'Forfaits populaires',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: kNightBlue,
            ),
          ),
          const SizedBox(height: 10),
          _FeaturedPlanCard(
            name: 'BEST SELLER 5 Go',
            price: '500 F',
            duration: '3 jours',
            badge: 'BEST SELLER',
            token: widget.token,
          ),
          _FeaturedPlanCard(
            name: '15 Go',
            price: '2 000 F',
            duration: '30 jours',
            token: widget.token,
          ),
          _FeaturedPlanCard(
            name: '30 Go',
            price: '3 800 F',
            duration: '30 jours',
            token: widget.token,
          ),
          const SizedBox(height: 20),
          // Connexion VPN
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        connected ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: connected ? kGreen : kMuted,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        connected ? 'Connecté' : 'Déconnecté',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: kNightBlue,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    connected
                        ? 'Serveur Auto • Débit en temps réel bientôt'
                        : 'Le VPN n’est pas connecté : connecte-le pour que les appareils partagés passent par NKC VPN.',
                    style: TextStyle(color: kMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        setState(() => connected = !connected);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              connected
                                  ? 'Connexion réelle : serveur non configuré ([À REMPLIR]). Mode simulation.'
                                  : 'Déconnecté.',
                            ),
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: connected ? Colors.red.shade600 : kGreen,
                      ),
                      child: Text(connected ? 'ARRÊTER' : 'DÉMARRER'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.connected});
  final bool connected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: connected ? kGreen.withValues(alpha: 0.15) : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        connected ? 'Connecté' : 'Déconnecté',
        style: TextStyle(
          color: connected ? kGreen : kMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _FeaturedPlanCard extends StatelessWidget {
  const _FeaturedPlanCard({
    required this.name,
    required this.price,
    required this.duration,
    required this.token,
    this.badge,
  });

  final String name;
  final String price;
  final String duration;
  final String token;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w700, color: kNightBlue),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: kGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge!,
                  style: const TextStyle(color: kGreen, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        subtitle: Text('$duration • $price', style: TextStyle(color: kMuted)),
        trailing: const Icon(Icons.chevron_right, color: kNightBlue),
        onTap: () => _showConfirm(context, name, price, duration, token),
      ),
    );
  }
}

void _showConfirm(
  BuildContext context,
  String name,
  String price,
  String duration,
  String token,
) {
  String network = 'Orange';
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModal) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Confirmer le forfait',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kNightBlue),
                ),
                const SizedBox(height: 12),
                Text('Forfait : $name'),
                Text('Prix : $price'),
                Text('Durée : $duration'),
                Text('Token : $token'),
                const SizedBox(height: 12),
                const Text('Réseau de paiement'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Orange'),
                      selected: network == 'Orange',
                      onSelected: (_) => setModal(() => network = 'Orange'),
                      selectedColor: kGreen.withValues(alpha: 0.2),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('MTN'),
                      selected: network == 'MTN',
                      onSelected: (_) => setModal(() => network = 'MTN'),
                      selectedColor: kGreen.withValues(alpha: 0.2),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Continuer vers WhatsApp',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          final now = DateTime.now();
                          final date =
                              '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} à ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                          final msg =
                              'Bonjour NKC VPN, je veux activer mon forfait :\n'
                              'Mon Token : $token\n'
                              'Forfait : $name\n'
                              'Prix : $price\n'
                              'Réseau : $network\n'
                              'Appareil : Android\n'
                              'Date : $date\n'
                              'J’ai fait le paiement, je joins ma capture d’écran de paiement. Merci d’activer mon forfait.';
                          openWhatsApp(kAdmin1, text: msg);
                          Navigator.pop(ctx);
                        },
                        child: const Text('Admin 1'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          final now = DateTime.now();
                          final date =
                              '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} à ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                          final msg =
                              'Bonjour NKC VPN, je veux activer mon forfait :\n'
                              'Mon Token : $token\n'
                              'Forfait : $name\n'
                              'Prix : $price\n'
                              'Réseau : $network\n'
                              'Appareil : Android\n'
                              'Date : $date\n'
                              'J’ai fait le paiement, je joins ma capture d’écran de paiement. Merci d’activer mon forfait.';
                          openWhatsApp(kAdmin2, text: msg);
                          Navigator.pop(ctx);
                        },
                        child: const Text('Admin 2'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      );
    },
  );
}

// ─── Forfaits ────────────────────────────────────────────────────────────────
class ForfaitsTab extends StatelessWidget {
  const ForfaitsTab({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Forfaits', style: TextStyle(fontWeight: FontWeight.w800, color: kNightBlue)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: token)),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _loadPlans(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: kGreen));
          }
          final plans = snap.data!;
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: plans.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ton token : $token',
                        style: const TextStyle(fontWeight: FontWeight.w600, color: kNightBlue),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: token));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Token copié')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copier mon token'),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: openChannel,
                          icon: const Icon(Icons.campaign_outlined),
                          label: const Text('Rejoindre la chaîne NKC VPN'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Grille officielle',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kNightBlue),
                      ),
                    ],
                  ),
                );
              }
              final p = plans[i - 1];
              final name = p['name'] as String;
              final price = p['price_fcfa'] as int;
              final days = p['days'] as int;
              final badge = p['badge'] as String?;
              final priceLabel = price == 0 ? '0 F (offert)' : '$price F';
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('$days jour${days > 1 ? 's' : ''} • $priceLabel'),
                  trailing: badge != null
                      ? Chip(
                          label: Text(badge, style: const TextStyle(fontSize: 10)),
                          backgroundColor: kGreen.withValues(alpha: 0.15),
                          labelStyle: const TextStyle(color: kGreen),
                          visualDensity: VisualDensity.compact,
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: () => _showConfirm(
                    context,
                    name,
                    priceLabel,
                    '$days jour${days > 1 ? 's' : ''}',
                    token,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadPlans() async {
    try {
      final raw = await rootBundle.loadString('assets/prices.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return (map['plans'] as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }
}

// ─── Partage ─────────────────────────────────────────────────────────────────
class PartageTab extends StatefulWidget {
  const PartageTab({super.key, required this.token});
  final String token;

  @override
  State<PartageTab> createState() => _PartageTabState();
}

class _PartageTabState extends State<PartageTab> {
  bool wifiOn = false;
  bool httpOn = true;
  bool socksOn = true;
  bool stopOnVpnDisconnect = false;
  String localIp = '192.168.43.1'; // placeholder — real IP later

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Partage', style: TextStyle(fontWeight: FontWeight.w800, color: kNightBlue)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: widget.token)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _StepCard(
            number: '1',
            title: 'Active ton Wi-Fi NKC',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Wi-Fi NKC'),
                  value: wifiOn,
                  activeColor: kGreen,
                  onChanged: (v) => setState(() => wifiOn = v),
                ),
                Text(
                  'Ton téléphone crée son propre Wi-Fi : le PC ou les autres téléphones s’y connectent directement.',
                  style: TextStyle(color: kMuted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Text(
                  'Ou utiliser point d’accès / USB (manuel).',
                  style: TextStyle(color: kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          _StepCard(
            number: '2',
            title: 'Copie ton IP + Ports',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CopyRow(label: 'Adresse IP', value: localIp),
                _CopyRow(label: 'Port HTTP', value: '44355'),
                _CopyRow(label: 'Port SOCKS', value: '10808'),
                const SizedBox(height: 8),
                Text(
                  'SOCKS5 gère aussi UDP (jeux, appels vidéo) et SOCKS4.',
                  style: TextStyle(color: kMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          _StepCard(
            number: '3',
            title: 'Choisis ton appareil',
            child: Column(
              children: [
                _GuideButton(
                  label: 'PC Windows',
                  onTap: () => _showGuide(
                    context,
                    'PC Windows',
                    '1. Rejoins le Wi-Fi NKC VPN.\n'
                    '2. Paramètres > Réseau et Internet > Proxy > Manuel : IP affichée, port 44355.\n'
                    '3. Ou script PAC.\n'
                    '4. Jeux / logiciels hors navigateur : client SOCKS5 sur port 10808.',
                  ),
                ),
                _GuideButton(
                  label: 'Android',
                  onTap: () => _showGuide(
                    context,
                    'Android',
                    '1. Wi-Fi > rejoins NKC VPN, appui long > Modifier.\n'
                    '2. Options avancées > Proxy Manuel, hôte = IP, port 44355.',
                  ),
                ),
                _GuideButton(
                  label: 'iPhone',
                  onTap: () => _showGuide(
                    context,
                    'iPhone',
                    '1. Réglages > Wi-Fi > (i) > Configurer le proxy.\n'
                    '2. Manuel : serveur = IP, port 44355 (ou Automatique avec script PAC).',
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Options', style: TextStyle(fontWeight: FontWeight.w700)),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('HTTP'),
                    value: httpOn,
                    onChanged: (v) => setState(() => httpOn = v ?? true),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('SOCKS'),
                    value: socksOn,
                    onChanged: (v) => setState(() => socksOn = v ?? true),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Arrêter le partage si le VPN se déconnecte'),
                    value: stopOnVpnDisconnect,
                    onChanged: (v) => setState(() => stopOnVpnDisconnect = v ?? false),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Pour un débit maximal, garde le téléphone en charge ou écran allumé.',
                    style: TextStyle(color: kMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showGuide(BuildContext context, String title, String body) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.number, required this.title, required this.child});
  final String number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: kGreen,
                  child: Text(number, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 10),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: kNightBlue)),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text('$label : $value')),
          IconButton(
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('$label copié')),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GuideButton extends StatelessWidget {
  const _GuideButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onTap,
          child: Text(label),
        ),
      ),
    );
  }
}

// ─── Compte ──────────────────────────────────────────────────────────────────
class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compte', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Token permanent', style: TextStyle(color: kMuted, fontSize: 13)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          token,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: kNightBlue,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: token));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Token copié')),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.campaign_outlined, color: kGreen),
            title: const Text('Rejoindre la chaîne'),
            onTap: openChannel,
          ),
          ListTile(
            leading: const Icon(Icons.support_agent, color: kNightBlue),
            title: const Text('Contacter Admin 1'),
            subtitle: Text('+$kAdmin1'),
            onTap: () => openWhatsApp(kAdmin1),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent, color: kNightBlue),
            title: const Text('Contacter Admin 2'),
            subtitle: Text('+$kAdmin2'),
            onTap: () => openWhatsApp(kAdmin2),
          ),
          ListTile(
            leading: const Icon(Icons.people_outline, color: kGreen),
            title: const Text('Parrainer un ami'),
            subtitle: const Text('Ramène 5 amis payants → 1 Go offert (1 fois / appareil)'),
            onTap: () {
              Share.share(
                'Salut ! Teste NKC VPN, 1 Go GRATUIT 24h pour tester. Mon code : $token. Mets mon code quand tu t’inscris. Chaîne NKC VPN : $kChannel',
              );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Historique des recharges et statut parrainage seront synchronisés avec le serveur (à configurer).',
              style: TextStyle(color: kMuted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
