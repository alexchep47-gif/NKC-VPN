import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Génère et conserve la paire de clés WireGuard sur l’appareil.
/// La clé privée ne quitte jamais le téléphone.
class WgKeypairService {
  WgKeypairService._();
  static final WgKeypairService instance = WgKeypairService._();

  static const _channel = MethodChannel('nkc.vpn/permissions');
  static const _kPriv = 'nkc_wg_private_key';
  static const _kPub = 'nkc_wg_public_key';

  String? privateKey;
  String? publicKey;

  Future<void> loadOrCreate() async {
    final prefs = await SharedPreferences.getInstance();
    privateKey = prefs.getString(_kPriv);
    publicKey = prefs.getString(_kPub);
    if (privateKey != null &&
        privateKey!.isNotEmpty &&
        publicKey != null &&
        publicKey!.isNotEmpty) {
      return;
    }
    await _generateAndStore(prefs);
  }

  Future<void> _generateAndStore(SharedPreferences prefs) async {
    try {
      final result = await _channel.invokeMethod<Map>('generateWgKeypair');
      if (result != null) {
        privateKey = result['privateKey'] as String?;
        publicKey = result['publicKey'] as String?;
      }
    } on PlatformException {
      // fallback handled below
    } on MissingPluginException {
      // tests
    }
    if (privateKey == null || publicKey == null) {
      // Dernier recours : pas de clé native — l’app affichera une erreur de connexion.
      return;
    }
    await prefs.setString(_kPriv, privateKey!);
    await prefs.setString(_kPub, publicKey!);
  }

  bool get hasKeys =>
      privateKey != null &&
      privateKey!.isNotEmpty &&
      publicKey != null &&
      publicKey!.isNotEmpty;
}
