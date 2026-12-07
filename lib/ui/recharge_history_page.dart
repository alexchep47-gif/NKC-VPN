import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';

class RechargeHistoryPage extends StatefulWidget {
  const RechargeHistoryPage({super.key});

  @override
  State<RechargeHistoryPage> createState() => _RechargeHistoryPageState();
}

class _RechargeHistoryPageState extends State<RechargeHistoryPage> {
  List<String> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('nkc_recharge_history') ?? [];
    if (mounted) setState(() => _items = list);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final muted = isDark ? kMutedDark : kMuted;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Historique des recharges',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: _items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Aucune recharge pour le moment.\nChoisis un forfait pour démarrer.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 15),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long, color: kGreen),
                    title: Text(_items[i]),
                  ),
                );
              },
            ),
    );
  }
}
