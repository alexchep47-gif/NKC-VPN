class AppConfig {
  const AppConfig({
    this.serverHost = '[À REMPLIR]',
    this.serverPort = '[À REMPLIR]',
    this.protocol = '[À REMPLIR]',
    this.apiBaseUrl = '[À REMPLIR]',
    this.apiKey = '[À REMPLIR]',
  });

  final String serverHost;
  final String serverPort;
  final String protocol;
  final String apiBaseUrl;
  final String apiKey;

  /// Configuration injectée au build par --dart-define.
  static final runtime = AppConfig(
    serverHost: String.fromEnvironment(
      'NKC_SERVER_HOST',
      defaultValue: '[À REMPLIR]',
    ),
    serverPort: String.fromEnvironment(
      'NKC_SERVER_PORT',
      defaultValue: '[À REMPLIR]',
    ),
    protocol: String.fromEnvironment(
      'NKC_PROTOCOL',
      defaultValue: '[À REMPLIR]',
    ),
    apiBaseUrl: normalizeApiBaseUrl(
      const String.fromEnvironment(
        'NKC_API_BASE_URL',
        defaultValue: '[À REMPLIR]',
      ),
    ),
    apiKey: String.fromEnvironment(
      'NKC_API_KEY',
      defaultValue: '[À REMPLIR]',
    ),
  );

  bool get canConnect =>
      !_isMissing(serverHost) &&
      !_isMissing(serverPort) &&
      !_isMissing(protocol) &&
      !_isMissing(apiBaseUrl);

  List<String> get missingKeys {
    final list = <String>[];
    if (_isMissing(serverHost)) list.add('NKC_SERVER_HOST');
    if (_isMissing(serverPort)) list.add('NKC_SERVER_PORT');
    if (_isMissing(protocol)) list.add('NKC_PROTOCOL');
    if (_isMissing(apiBaseUrl)) list.add('NKC_API_BASE_URL');
    if (_isMissing(apiKey)) list.add('NKC_API_KEY');
    return list;
  }

  bool get isComplete => missingKeys.isEmpty;

  /// Port HTTPS public réservé à l’API NKC sur le serveur de production.
  /// Le port 443 sert au service WireGuard/Xray et ne parle pas HTTPS API.
  static String normalizeApiBaseUrl(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'nkcvpn.duckdns.org' ||
        uri.port != 443) {
      return trimmed;
    }
    return uri.replace(port: 8443).toString();
  }

  static bool _isMissing(String value) =>
      value.trim().isEmpty || value.contains('[À REMPLIR');
}
