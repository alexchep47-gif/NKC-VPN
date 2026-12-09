class AppConfig {
  const AppConfig({
    this.apiBaseUrl = const String.fromEnvironment(
      'NKC_API_BASE_URL',
      defaultValue: 'https://nkcvpn.duckdns.org:2053/panel/',
    ),
  });

  final String apiBaseUrl;

  bool get canConnect => !_isMissing(apiBaseUrl);

  List<String> get missingKeys {
    final list = <String>[];
    if (_isMissing(apiBaseUrl)) list.add('NKC_API_BASE_URL');
    return list;
  }

  bool get isComplete => missingKeys.isEmpty;

  static bool _isMissing(String value) =>
      value.trim().isEmpty || value.contains('[À REMPLIR');
}
