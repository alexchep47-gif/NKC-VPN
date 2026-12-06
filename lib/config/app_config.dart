import 'generated_config.dart';

const requiredConfigKeys = <String>[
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

class AppConfig {
  const AppConfig(this.values);

  const AppConfig.generated() : values = generatedConfigValues;

  final Map<String, String> values;

  String value(String key) => values[key] ?? '';

  List<String> get missingKeys => requiredConfigKeys
      .where((key) => _isMissing(values[key]))
      .toList(growable: false);

  bool get isComplete => missingKeys.isEmpty;

  bool get canConnect =>
      !_isMissing(value('NKC_SERVER_HOST')) &&
      !_isMissing(value('NKC_SERVER_PORT')) &&
      !_isMissing(value('NKC_PROTOCOL')) &&
      !_isMissing(value('NKC_API_BASE_URL')) &&
      !_isMissing(value('NKC_API_KEY'));
}

bool _isMissing(String? value) {
  if (value == null || value.trim().isEmpty) {
    return true;
  }

  return value.contains('[À REMPLIR');
}
