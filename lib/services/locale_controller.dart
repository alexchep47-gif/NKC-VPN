import 'package:flutter/foundation.dart';

import 'settings_store.dart';

/// Notifie l'UI quand la langue change.
class LocaleController extends ChangeNotifier {
  LocaleController._();
  static final LocaleController instance = LocaleController._();

  String get language => SettingsStore.instance.language;

  Future<void> setLanguage(String code) async {
    await SettingsStore.instance.setLanguage(code);
    notifyListeners();
  }
}
