import 'dart:io';

const keys = <String>[
  'NKC_SERVER_HOST',
  'NKC_SERVER_PORT',
  'NKC_PROTOCOL',
  'NKC_API_BASE_URL',
  'NKC_API_KEY',
  'NKC_WHATSAPP_NUMBER',
  'NKC_WHATSAPP_LINK',
  'NKC_PLAN_1_NAME',
  'NKC_PLAN_1_GB',
  'NKC_PLAN_1_DAYS',
  'NKC_PLAN_1_PRICE_FCFA',
  'NKC_PLAN_2_NAME',
  'NKC_PLAN_2_GB',
  'NKC_PLAN_2_DAYS',
  'NKC_PLAN_2_PRICE_FCFA',
  'NKC_PLAN_3_NAME',
  'NKC_PLAN_3_GB',
  'NKC_PLAN_3_DAYS',
  'NKC_PLAN_3_PRICE_FCFA',
  'NKC_SUPPORT_EMAIL',
  'NKC_PRIVACY_URL',
  'NKC_TERMS_URL',
];

const placeholders = <String, String>{
  'NKC_SERVER_HOST': '[À REMPLIR — IP OU DOMAINE]',
  'NKC_SERVER_PORT': '[À REMPLIR]',
  'NKC_PROTOCOL': '[À REMPLIR — VLESS / SSH / WireGuard / ...]',
  'NKC_API_BASE_URL': '[À REMPLIR — URL PANEL / API TOKEN]',
  'NKC_API_KEY': '[À REMPLIR]',
  'NKC_WHATSAPP_NUMBER': '[À REMPLIR]',
  'NKC_WHATSAPP_LINK': '[À REMPLIR]',
  'NKC_PLAN_1_NAME': '[À REMPLIR]',
  'NKC_PLAN_1_GB': '[À REMPLIR]',
  'NKC_PLAN_1_DAYS': '[À REMPLIR]',
  'NKC_PLAN_1_PRICE_FCFA': '[À REMPLIR]',
  'NKC_PLAN_2_NAME': '[À REMPLIR]',
  'NKC_PLAN_2_GB': '[À REMPLIR]',
  'NKC_PLAN_2_DAYS': '[À REMPLIR]',
  'NKC_PLAN_2_PRICE_FCFA': '[À REMPLIR]',
  'NKC_PLAN_3_NAME': '[À REMPLIR]',
  'NKC_PLAN_3_GB': '[À REMPLIR]',
  'NKC_PLAN_3_DAYS': '[À REMPLIR]',
  'NKC_PLAN_3_PRICE_FCFA': '[À REMPLIR]',
  'NKC_SUPPORT_EMAIL': '[À REMPLIR]',
  'NKC_PRIVACY_URL': '[À REMPLIR]',
  'NKC_TERMS_URL': '[À REMPLIR]',
};

Future<void> main() async {
  final envFile = File('.env');
  final values = Map<String, String>.from(placeholders);

  if (await envFile.exists()) {
    for (final line in await envFile.readAsLines()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        continue;
      }

      final separator = trimmed.indexOf('=');
      if (separator <= 0) {
        continue;
      }

      final key = trimmed.substring(0, separator).trim();
      final value = trimmed.substring(separator + 1).trim();
      if (keys.contains(key) && value.isNotEmpty) {
        values[key] = value;
      }
    }
  }

  final output = StringBuffer(
    '''// Fichier généré par tool/generate_config.dart.\n// Ne pas éditer manuellement.\n\nconst generatedConfigValues = <String, String>{\n''',
  );
  for (final key in keys) {
    output.writeln("  '$key': '${_escape(values[key]!)}',");
  }
  output.writeln('};');

  final outputFile = File('lib/config/generated_config.dart');
  await outputFile.parent.create(recursive: true);
  await outputFile.writeAsString(output.toString());
  stdout.writeln('Configuration générée dans ${outputFile.path}.');
}

String _escape(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll("'", r"\'")
    .replaceAll('\n', r'\n');
