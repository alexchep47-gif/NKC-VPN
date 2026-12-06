class ActivationApiClient {
  const ActivationApiClient({this.baseUrl = ''});

  final String baseUrl;

  Future<Map<String, dynamic>?> activate(String token) async {
    if (baseUrl.isEmpty || baseUrl.contains('[À REMPLIR')) {
      return null;
    }
    // Real HTTP call when API is ready.
    return null;
  }
}
