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

  test('without mobile data nor Wi-Fi, says so instead of the tunnel error', () async {
    const channel = MethodChannel('nkc.vpn/permissions');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'requestVpnPermission' => true,
        'startTunnel' => true,
        'tunnelState' => 'error',
        'tunnelError' => 'Internet test failed: timeout',
        'networkState' => 'offline',
        _ => null,
      };
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final vpn = VpnService(isAndroid: true);
    expect(await vpn.connect({'host': 'example.invalid'}), isFalse);
    expect(vpn.errorMessage, contains('Pas de connexion Internet'));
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
    expect(methods, ['requestVpnPermission', 'startTunnel', 'tunnelState', 'tunnelError', 'networkState']);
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

  test('shows a tunnel that was already running before the app opened', () async {
    const channel = MethodChannel('nkc.vpn/permissions');
    var native = 'connected';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => native);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final vpn = VpnService(isAndroid: true);
    var notifications = 0;
    vpn.addListener(() => notifications++);
    await vpn.refreshState();
    expect(vpn.isConnected, isTrue);

    native = 'disconnected';
    await vpn.refreshState();
    expect(vpn.isConnected, isFalse);
    expect(notifications, 2);
  });

  test('connects only when the native side confirms it', () async {
    const channel = MethodChannel('nkc.vpn/permissions');
    final states = ['connecting', 'connected'];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            channel,
            (call) async =>
                call.method == 'tunnelState' ? states.removeAt(0) : true);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final vpn = VpnService(isAndroid: true);
    expect(await vpn.connect({'serverHost': 'example.invalid'}), isTrue);
    expect(vpn.isConnected, isTrue);
    expect(states, isEmpty);
  });
}
