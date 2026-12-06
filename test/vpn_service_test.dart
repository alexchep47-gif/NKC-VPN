import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/vpn_service.dart';

void main() {
  test('VPN service starts disconnected',
      () {
    final vpn = VpnService();
    expect(vpn.state, VpnState.disconnected);
  });
}
