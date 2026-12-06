import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/activation_api_client.dart';

void main() {
  test('activation returns null when API not configured',
      () async {
    const client = ActivationApiClient();
    final result = await client.activate('NKC-123456');
    expect(result, isNull);
  });
}
