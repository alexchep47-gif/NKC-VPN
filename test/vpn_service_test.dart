import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/vpn_service.dart';

void main() {
  setUp(() {
    VpnService.instance.applyNativeStage('disconnected');
  });

  test('VPN service starts disconnected', () {
    final vpn = VpnService();
    expect(vpn.state, VpnState.disconnected);
  });

  test('maps native tunnel stages to app states', () {
    expect(VpnService.stateForNativeStage('connecting'), VpnState.connecting);
    expect(VpnService.stateForNativeStage('connected'), VpnState.connected);
    expect(
        VpnService.stateForNativeStage('disconnecting'), VpnState.disconnected);
    expect(
        VpnService.stateForNativeStage('disconnected'), VpnState.disconnected);
  });

  test('ignores unknown native stages', () {
    expect(VpnService.stateForNativeStage('unknown'), isNull);
    expect(VpnService.stateForNativeStage(null), isNull);
  });

  test('native stage updates notify listeners', () {
    final vpn = VpnService();
    var notified = false;
    void listener() => notified = true;
    vpn.addListener(listener);

    vpn.applyNativeStage('connected');

    expect(vpn.state, VpnState.connected);
    expect(notified, isTrue);
    vpn.removeListener(listener);
    vpn.applyNativeStage('disconnected');
  });
}
