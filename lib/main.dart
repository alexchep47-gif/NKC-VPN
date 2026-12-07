import 'package:material_ui/material_ui.dart';

import 'constants.dart';
import 'services/locale_controller.dart';
import 'services/notification_service.dart';
import 'services/settings_store.dart';
import 'theme/theme_controller.dart';
import 'ui/main_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.instance.load();
  await SettingsStore.instance.load();
  await NkcNotifications.instance.init();
  runApp(const NkcVpnApp());
}

ThemeData _buildLightTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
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
    cardTheme: CardThemeData(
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
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kCard,
      indicatorColor: kGreen.withValues(alpha: 0.15),
    ),
  );
}

ThemeData _buildDarkTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: kGreen,
      primary: kGreen,
      secondary: const Color(0xFF93C5FD),
      brightness: Brightness.dark,
      surface: kCardDark,
    ),
    scaffoldBackgroundColor: kBgDark,
    appBarTheme: const AppBarTheme(
      backgroundColor: kBgDark,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: kCardDark,
      elevation: 2,
      shadowColor: Colors.black45,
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
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kCardDark,
      indicatorColor: kGreen.withValues(alpha: 0.25),
    ),
  );
}

class NkcVpnApp extends StatefulWidget {
  const NkcVpnApp({super.key});

  @override
  State<NkcVpnApp> createState() => _NkcVpnAppState();
}

class _NkcVpnAppState extends State<NkcVpnApp> {
  @override
  void initState() {
    super.initState();
    ThemeController.instance.addListener(_rebuild);
    LocaleController.instance.addListener(_rebuild);
  }

  @override
  void dispose() {
    ThemeController.instance.removeListener(_rebuild);
    LocaleController.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = LocaleController.instance.language;
    return MaterialApp(
      title: 'NKC VPN',
      debugShowCheckedModeBanner: false,
      theme: _buildLightTheme(),
      darkTheme: _buildDarkTheme(),
      themeMode: ThemeController.instance.mode,
      locale: Locale(lang),
      home: const MainShell(key: ValueKey('shell')),
      builder: (context, child) => KeyedSubtree(
        key: ValueKey(lang),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
