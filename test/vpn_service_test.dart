import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/vpn_service.dart';

void main() {
  test('connection service starts disconnected', () {
    final vpn = VpnService();
    expect(vpn.state, VpnState.disconnected);
    expect(vpn.isConnected, isFalse);
  });

  test('native stage compatibility stream remains empty', () async {
    expect(VpnService.stateForNativeStage('connected'), isNull);
    expect(VpnService.stateForNativeStage(null), isNull);
    expect(await VpnService.instance.vpnStageSnapshot.isEmpty, isTrue);
  });

  test('connection is refused without a native VLESS client', () async {
    final vpn = VpnService();
    final started = await vpn.connect(token: 'NKC-AB12-CD34-EF56-GH78-IJ90-KL12');
    expect(started, isFalse);
    expect(vpn.state, VpnState.error);
    expect(vpn.lastErrorMessage, contains('VLESS/Reality'));
  });

  test('disconnect returns to disconnected state', () async {
    final vpn = VpnService();
    await vpn.disconnect();
    expect(vpn.state, VpnState.disconnected);
    expect(vpn.isConnected, isFalse);
  });
}
