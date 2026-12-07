import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../services/locale_controller.dart';
import '../services/settings_store.dart';

class LanguagePage extends StatefulWidget {
  const LanguagePage({super.key});

  @override
  State<LanguagePage> createState() => _LanguagePageState();
}

class _LanguagePageState extends State<LanguagePage> {
  late String _lang;

  @override
  void initState() {
    super.initState();
    _lang = SettingsStore.instance.language;
  }

  Future<void> _select(String code) async {
    await LocaleController.instance.setLanguage(code);
    if (!mounted) return;
    setState(() => _lang = code);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(code == 'fr' ? 'Langue : Français' : 'Language: English'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _lang == 'en' ? 'Language' : 'Langue',
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                RadioListTile<String>(
                  value: 'fr',
                  groupValue: _lang,
                  title: const Text('Français'),
                  activeColor: kGreen,
                  onChanged: (v) {
                    if (v != null) _select(v);
                  },
                ),
                const Divider(height: 1),
                RadioListTile<String>(
                  value: 'en',
                  groupValue: _lang,
                  title: const Text('English'),
                  activeColor: kGreen,
                  onChanged: (v) {
                    if (v != null) _select(v);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
