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

  test('maps API failures to actionable connection errors', () {
    expect(VpnService.apiFailureMessage(0), contains('injoignable'));
    expect(VpnService.apiFailureMessage(400), contains('invalide'));
    expect(VpnService.apiFailureMessage(401), contains('clé API'));
    expect(VpnService.apiFailureMessage(410), contains('forfait'));
    expect(VpnService.apiFailureMessage(429), contains('Trop de tentatives'));
    expect(VpnService.apiFailureMessage(503), contains('WireGuard'));
  });

  test('does not accept a recent but pre-attempt WireGuard handshake', () {
    const startedAt = 100000;
    expect(VpnService.isHandshakeFromAttempt(startedAt - 1000, startedAt),
        isFalse);
    expect(
        VpnService.isHandshakeFromAttempt(startedAt - 1, startedAt), isFalse);
    expect(VpnService.isHandshakeFromAttempt(startedAt, startedAt), isTrue);
    expect(VpnService.isHandshakeFromAttempt(startedAt + 1, startedAt), isTrue);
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
