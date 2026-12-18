import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/vpn_route.dart';

void main() {
  final profile = <String, dynamic>{
    'serverHost': '203.0.113.1',
    'serverPort': 8444,
    'uuid': '11111111-2222-4333-8444-555555555555',
    'flow': 'xtls-rprx-vision',
    'security': 'reality',
    'transport': 'tcp',
    'publicKey': 'pk',
    'routes': [
      {'id': 'orange', 'serverHost': 'ws.example', 'serverPort': 80, 'flow': '', 'security': 'tls', 'transport': 'ws', 'path': '/p'},
      {'id': 'mtn', 'serverHost': 'ws.example', 'serverPort': 443, 'flow': '', 'security': 'tls', 'transport': 'ws', 'path': '/p'},
    ],
  };

  test('Orange uses WebSocket + TLS on port 80 with the same account', () {
    final list = candidateProfiles(profile, VpnRoute.orange);
    expect(list, hasLength(1));
    expect(list.single.id, 'orange');
    final p = list.single.profile;
    expect(p['serverPort'], 80);
    expect(p['transport'], 'ws');
    expect(p['security'], 'tls');
    expect(p['flow'], '');
    expect(p['uuid'], profile['uuid']);
    expect(p.containsKey('routes'), isFalse);
  });

  test('MTN uses port 443', () {
    expect(candidateProfiles(profile, VpnRoute.mtn).single.profile['serverPort'], 443);
  });

  test('Standard keeps Reality untouched', () {
    final p = candidateProfiles(profile, VpnRoute.standard).single.profile;
    expect(p['security'], 'reality');
    expect(p['serverPort'], 8444);
    expect(p.containsKey('routes'), isFalse);
  });

  test('Auto tries every way, last working first', () {
    expect(candidateProfiles(profile, VpnRoute.auto).map((c) => c.id), ['standard', 'orange', 'mtn']);
    expect(candidateProfiles(profile, VpnRoute.auto, lastWorking: 'mtn').map((c) => c.id),
        ['mtn', 'standard', 'orange']);
  });

  test('A way the server does not offer falls back to Standard', () {
    final old = Map<String, dynamic>.of(profile)..remove('routes');
    final list = candidateProfiles(old, VpnRoute.orange);
    expect(list.single.id, 'standard');
    expect(list.single.profile['security'], 'reality');
    expect(candidateProfiles(old, VpnRoute.auto).map((c) => c.id), ['standard']);
  });

  test('Unknown stored choice means automatic', () {
    expect(VpnRoute.parse('nope'), VpnRoute.auto);
    expect(VpnRoute.parse('mtn'), VpnRoute.mtn);
  });
}
