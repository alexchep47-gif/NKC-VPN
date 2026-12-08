class AppConfig {
  const AppConfig({
    this.serverHost = '77.216.224.147',
    this.serverPort = '51820',
    this.protocol = 'wireguard',
    this.apiBaseUrl = 'https://nkcvpn.duckdns.org',
    this.apiKey = '',
  });

  final String serverHost;
  final String serverPort;
  final String protocol;
  final String apiBaseUrl;
  final String apiKey;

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

  bool get isComplete =>
      !_isMissing(serverHost) &&
      !_isMissing(serverPort) &&
      !_isMissing(protocol) &&
      !_isMissing(apiBaseUrl);

  static bool _isMissing(String value) =>
      value.trim().isEmpty || value.contains('[À REMPLIR');
}
