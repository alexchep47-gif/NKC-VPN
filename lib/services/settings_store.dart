import 'package:shared_preferences/shared_preferences.dart';

/// Préférences utilisateur NKC VPN (persistance locale).
class SettingsStore {
  SettingsStore._();
  static final SettingsStore instance = SettingsStore._();

  static const _kShare = 'nkc_share_on';
  static const _kHighPerf = 'nkc_high_perf';
  static const _kCompress = 'nkc_data_compress';
  static const _kLang = 'nkc_lang';
  static const _kReferrals = 'nkc_referral_count';
  static const _kBonusClaimed = 'nkc_referral_bonus_claimed';
  static const _kSponsorCode = 'nkc_sponsor_code';
  static const _kSponsorCodeSaved = 'nkc_sponsor_code_saved';

  bool shareOn = false;
  bool highPerf = true;
  bool dataCompress = true;
  String language = 'fr'; // fr | en
  int referralCount = 0;
  bool bonusClaimed = false;
  String? sponsorCode;
  bool sponsorCodeSaved = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    shareOn = p.getBool(_kShare) ?? false;
    highPerf = p.getBool(_kHighPerf) ?? true;
    dataCompress = p.getBool(_kCompress) ?? true;
    language = p.getString(_kLang) ?? 'fr';
    referralCount = p.getInt(_kReferrals) ?? 0;
    bonusClaimed = p.getBool(_kBonusClaimed) ?? false;
    sponsorCode = p.getString(_kSponsorCode);
    sponsorCodeSaved = p.getBool(_kSponsorCodeSaved) ?? sponsorCode != null;
  }

  Future<void> setShare(bool v) async {
    shareOn = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kShare, v);
  }

  Future<void> setHighPerf(bool v) async {
    highPerf = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kHighPerf, v);
  }

  Future<void> setCompress(bool v) async {
    dataCompress = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kCompress, v);
  }

  Future<void> setLanguage(String code) async {
    language = code;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLang, code);
  }

  /// Compteur de parrainage validé côté serveur : max 5.
  Future<void> recordReferral() async {
    if (bonusClaimed) return;
    if (referralCount >= 5) return;
    referralCount += 1;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kReferrals, referralCount);
  }

  Future<bool> saveSponsorCode(String code, {required String ownToken}) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty || normalized == ownToken.trim().toUpperCase()) {
      return false;
    }
    sponsorCode = normalized;
    sponsorCodeSaved = true;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSponsorCode, normalized);
    await p.setBool(_kSponsorCodeSaved, true);
    return true;
  }

  Future<void> claimBonus() async {
    if (referralCount < 5 || bonusClaimed) return;
    bonusClaimed = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kBonusClaimed, true);
  }

  bool get referralBonusReady => referralCount >= 5 && !bonusClaimed;
  bool get hasReferralBadge => referralCount >= 5 || bonusClaimed;
}
