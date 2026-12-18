import 'package:shared_preferences/shared_preferences.dart';

/// Préférences utilisateur NKC VPN (persistance locale).
class SettingsStore {
  SettingsStore._();
  static final SettingsStore instance = SettingsStore._();

  static const _kShare = 'nkc_share_on';
  static const _kLang = 'nkc_lang';
  static const _kReferrals = 'nkc_referral_count';
  static const _kBonusClaimed = 'nkc_referral_bonus_claimed';
  static const _kRoute = 'nkc_vpn_route';
  static const _kLastRoute = 'nkc_vpn_last_route';

  bool shareOn = false;
  String language = 'fr'; // fr | en
  int referralCount = 0;
  bool bonusClaimed = false;

  /// Voie d’accès choisie (auto, standard, orange, mtn) et dernière qui a marché.
  String vpnRoute = 'auto';
  String? lastWorkingRoute;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    shareOn = p.getBool(_kShare) ?? false;
    // Anciens réglages sans effet réel (« haute performance », « compression ») : effacés.
    await p.remove('nkc_high_perf');
    await p.remove('nkc_data_compress');
    language = p.getString(_kLang) ?? 'fr';
    referralCount = p.getInt(_kReferrals) ?? 0;
    bonusClaimed = p.getBool(_kBonusClaimed) ?? false;
    vpnRoute = p.getString(_kRoute) ?? 'auto';
    lastWorkingRoute = p.getString(_kLastRoute);
  }

  Future<void> setVpnRoute(String id) async {
    vpnRoute = id;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kRoute, id);
  }

  Future<void> setLastWorkingRoute(String id) async {
    lastWorkingRoute = id;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastRoute, id);
  }

  Future<void> setShare(bool v) async {
    shareOn = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kShare, v);
  }

  Future<void> setLanguage(String code) async {
    language = code;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLang, code);
  }

  /// Parrainage : max 5, badge 1 Go une fois atteint.
  Future<void> recordReferral() async {
    if (bonusClaimed) return;
    if (referralCount >= 5) return;
    referralCount += 1;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kReferrals, referralCount);
    if (referralCount >= 5) {
      bonusClaimed = true;
      await p.setBool(_kBonusClaimed, true);
    }
  }

  bool get hasReferralBadge => referralCount >= 5 || bonusClaimed;
}
