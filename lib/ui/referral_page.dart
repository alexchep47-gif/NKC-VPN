import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants.dart';
import '../services/nkc_api_client.dart';

class ReferralPage extends StatefulWidget {
  const ReferralPage({super.key});

  @override
  State<ReferralPage> createState() => _ReferralPageState();
}

class _ReferralPageState extends State<ReferralPage> {
  Map<String, dynamic>? _stats;
  String? _error;
  bool _loading = true;
  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response = await ClientSessionService.instance.referralStats();
      if (!mounted) return;
      setState(() {
        _stats = response;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _apply() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    try {
      await ClientSessionService.instance.applyReferral(code);
      _codeController.clear();
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copié')));
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats ?? const <String, dynamic>{};
    final code = stats['code'] as String? ?? '';
    final link = stats['link'] as String? ?? '';
    final history = (stats['history'] as List<dynamic>? ?? const <dynamic>[]);
    return Scaffold(
      appBar: AppBar(title: const Text('Parrainage')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kGreen))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
                const Text('Partage ton code, gagne des jours gratuits.', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Card(child: ListTile(title: const Text('Mon code'), subtitle: Text(code.isEmpty ? 'Non disponible' : code), trailing: IconButton(icon: const Icon(Icons.copy), onPressed: code.isEmpty ? null : () => _copy(code)))),
                Card(child: ListTile(title: const Text('Mon lien'), subtitle: Text(link, maxLines: 2, overflow: TextOverflow.ellipsis), trailing: IconButton(icon: const Icon(Icons.copy), onPressed: link.isEmpty ? null : () => _copy(link)))),
                FilledButton.icon(onPressed: link.isEmpty ? null : () => Share.share(link), icon: const Icon(Icons.share), label: const Text('Partager')),
                const SizedBox(height: 12),
                Text('Filleuls : ${stats['total'] ?? 0} · Actifs : ${stats['active'] ?? 0}'),
                Text('Jours gagnés ce mois : ${stats['rewardsDaysThisMonth'] ?? 0}/30'),
                const SizedBox(height: 20),
                const Text('J’ai un code de parrainage', style: TextStyle(fontWeight: FontWeight.w700)),
                Row(children: [Expanded(child: TextField(controller: _codeController, decoration: const InputDecoration(hintText: 'NKC-XXXXXX'))), const SizedBox(width: 8), FilledButton(onPressed: _apply, child: const Text('Appliquer'))]),
                const SizedBox(height: 20),
                const Text('Historique', style: TextStyle(fontWeight: FontWeight.w700)),
                ...history.map((item) => ListTile(title: Text('${item['status']}'), subtitle: Text('${item['createdAt']}'))),
              ],
            ),
    );
  }
}
