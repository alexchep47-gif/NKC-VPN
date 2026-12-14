import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/vpn_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('VPN service starts disconnected',
      () {
    final vpn = VpnService();
    expect(vpn.state, VpnState.disconnected);
  });

  test('reads the exact native tunnel error', () async {
    const channel = MethodChannel('nkc.vpn/permissions');
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'requestVpnPermission' => true,
        'startTunnel' => true,
        'tunnelState' => 'error',
        'tunnelError' => 'IllegalStateException: libXray rejected: missing datDir',
        _ => null,
      };
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final vpn = VpnService(isAndroid: true);
    expect(await vpn.connect({'host': 'example.invalid'}), isFalse);
    expect(vpn.state, VpnState.error);
    expect(vpn.errorMessage, 'IllegalStateException: libXray rejected: missing datDir');
    expect(methods, ['requestVpnPermission', 'startTunnel', 'tunnelState', 'tunnelError']);
  });

  test('exposes the PlatformException message', () async {
    const channel = MethodChannel('nkc.vpn/permissions');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestVpnPermission') return true;
      if (call.method == 'startTunnel') {
        throw PlatformException(code: 'TUNNEL_START', message: 'native start failure');
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final vpn = VpnService(isAndroid: true);
    expect(await vpn.connect({'host': 'example.invalid'}), isFalse);
    expect(vpn.state, VpnState.error);
    expect(vpn.errorMessage, 'native start failure');
  });
}
