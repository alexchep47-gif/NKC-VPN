import '../services/settings_store.dart';

/// Chaînes FR/EN selon la langue choisie — utilisées sur toutes les pages.
class S {
  S._();
  static bool get isEn => SettingsStore.instance.language == 'en';

  static String get settings => isEn ? 'Settings' : 'Paramètres';
  static String get home => isEn ? 'Home' : 'Accueil';
  static String get plans => isEn ? 'Plans' : 'Forfaits';
  static String get share => isEn ? 'Share' : 'Partage';
  static String get account => isEn ? 'ACCOUNT' : 'COMPTE';
  static String get connection => isEn ? 'CONNECTION' : 'CONNEXION';
  static String get appearance => isEn ? 'APPEARANCE' : 'APPARENCE';
  static String get help => isEn ? 'HELP' : 'AIDE';
  static String get myToken => isEn ? 'My Token' : 'Mon Token';
  static String get copy => isEn ? 'Copy' : 'Copier';
  static String get tokenCopied => isEn ? 'Token copied' : 'Token copié';
  static String get rechargeHistory =>
      isEn ? 'Top-up history' : 'Historique des recharges';
  static String get referFriend => isEn ? 'Refer a friend' : 'Parrainer un ami';
  static String get referSubtitle =>
      isEn ? 'Refer 5 friends = 1 GB free' : 'Parraine 5 amis = 1 Go gratuit';
  static String get shareConnection =>
      isEn ? 'Share my connection' : 'Partager ma connexion';
  static String get highPerf =>
      isEn ? 'High performance mode' : 'Mode haute performance';
  static String get compress =>
      isEn ? 'Data compression' : 'Compression des données';
  static String get darkMode => isEn ? 'Dark mode' : 'Mode sombre';
  static String get language => isEn ? 'Language' : 'Langue';
  static String get support => isEn ? 'Support' : 'Support';
  static String get about => isEn ? 'About NKC VPN' : 'À propos NKC VPN';
  static String get admin => isEn ? 'Admin' : 'Admin';
  static String get connect => isEn ? 'CONNECT' : 'CONNECTER';
  static String get disconnect => isEn ? 'DISCONNECT' : 'DÉCONNECTER';
  static String get connected => isEn ? 'Connected' : 'Connecté';
  static String get disconnected => isEn ? 'Disconnected' : 'Déconnecté';
  static String get remainingGb => isEn ? 'GB left' : 'Go restants';
  static String get noPlan => isEn ? 'No active plan' : 'Aucun forfait actif';
  static String get expiresOn => isEn ? 'Expires on' : 'Expire le';
  static String get bandwidth => isEn ? 'Bandwidth' : 'Bande passante';
  static String get liveSpeed => isEn ? 'Live throughput' : 'Débit en direct';
  static String get connectToSee =>
      isEn ? 'Connect to see your throughput' : 'Connecte-toi pour voir ton débit';
  static String get featured => isEn ? 'Featured' : 'Mis en avant';
  static String get terms => isEn ? 'Terms of use' : "Conditions d'utilisation";
  static String get privacy =>
      isEn ? 'Privacy policy' : 'Politique de confidentialité';
  static String get contactUs => isEn ? 'Contact us' : 'Nous contacter';
  static String get developedBy => isEn ? 'Developed by' : 'Développé par';
  static String get checkUpdates =>
      isEn ? 'Check for updates' : 'Vérifier les mises à jour';
  static String get slogan =>
      isEn ? 'A fast, stable and simple VPN.' : 'Un VPN rapide, stable et simple.';
  static String get hotspotAction =>
      isEn ? 'Open hotspot settings' : 'Ouvrir les réglages du point d’accès';
  static String get hotspotInstructions => isEn
      ? 'Open Android settings, then turn on the Wi‑Fi hotspot on your device.'
      : 'Ouvre les réglages Android, puis active le point d’accès Wi-Fi sur ton appareil.';
  static String get hotspotOpenSettingsHint => isEn
      ? 'Opens Android hotspot settings; you must enable it there.'
      : 'Ouvre les réglages Android ; active le point d’accès depuis cette page.';
  static String get hotspotSettingsOpened => isEn
      ? 'Hotspot settings opened. Turn on the access point there.'
      : 'Réglages du point d’accès ouverts. Active-le depuis cette page.';
  static String get hotspotSettingsUnavailable => isEn
      ? 'Android hotspot settings could not be opened.'
      : 'Impossible d’ouvrir les réglages du point d’accès Android.';
  static String get hotspotImportant => isEn ? 'Important' : 'À savoir';
  static String get hotspotDisclaimer => isEn
      ? 'Android requires you to enable the hotspot in system settings. Devices connected to it are not automatically routed through the NKC VPN tunnel.'
      : 'Android demande d’activer le point d’accès dans les réglages système. Les appareils connectés ne sont pas automatiquement protégés par le tunnel NKC VPN.';
  static String get adminApiKey =>
      isEn ? 'VPS admin API key' : 'Clé API admin du VPS';
  static String get adminApiKeyHint => isEn
      ? 'Used only for this request; it is not stored on the device.'
      : 'Utilisée uniquement pour cette demande ; elle n’est pas enregistrée sur l’appareil.';
  static String get activationFailed => isEn
      ? 'Activation failed. Check the VPS key and server connection.'
      : 'Activation échouée. Vérifie la clé du VPS et la connexion au serveur.';
  static String get inviteFriend => isEn ? 'Invite a friend' : 'Inviter un ami';
  static String get accessDenied => isEn ? 'Access denied.' : 'Accès refusé.';
  static String get adminSpace =>
      isEn ? 'Administrator area' : 'Espace administrateur';
  static String get adminCode => isEn ? 'Admin code' : 'Code admin';
  static String get cancel => isEn ? 'Cancel' : 'Annuler';
  static String get enter => isEn ? 'Enter' : 'Entrer';
  static String get planActivatedTitle =>
      isEn ? 'Plan activated' : 'Forfait activé';
  static String planActivatedBody(String name, String gb) => isEn
      ? 'Your plan « $name » ($gb) is now active.'
      : 'Ton forfait « $name » ($gb) est maintenant actif.';
  static String get noServerData => isEn
      ? 'No live server data yet. Only real local records are shown.'
      : 'Pas encore de données serveur en direct. Seuls les enregistrements locaux réels s’affichent.';
  static String get downloadPdf => isEn ? 'Download report file' : 'Télécharger le fichier';
  static String get downloadImage => isEn ? 'Download image' : 'Télécharger l’image';
  static String get bandwidthLimit =>
      isEn ? 'Bandwidth limit (Mbps)' : 'Limite de bande passante (Mb/s)';
  static String get unlimited => isEn ? 'Unlimited' : 'Illimité';
  static String get free => isEn ? 'Free' : 'Gratuit';
  static String day(int n) => isEn
      ? (n == 1 ? '1 day' : '$n days')
      : (n == 1 ? '1 jour' : '$n jours');
  static String get plansUnavailable => isEn
      ? 'Plans are not available right now.'
      : 'Les forfaits ne sont pas disponibles pour le moment.';
  static String get retry => isEn ? 'Retry' : 'Réessayer';
  static String get confirmPlan => isEn ? 'Confirm plan' : 'Confirmer le forfait';
  static String get planLabel => isEn ? 'Plan' : 'Forfait';
  static String get priceLabel => isEn ? 'Price' : 'Prix';
  static String get durationLabel => isEn ? 'Duration' : 'Durée';
  static String get paymentNetwork =>
      isEn ? 'Payment network' : 'Réseau de paiement';
  static String get sendWhatsApp => isEn
      ? 'Send the request on WhatsApp'
      : 'Envoyer la demande sur WhatsApp';
  static String get supportIntro => isEn
      ? 'Have a question or an issue? Contact a WhatsApp administrator.'
      : 'Une question ou un problème ? Contacte un administrateur WhatsApp.';
  static String get whatsappChannel =>
      isEn ? 'NKC VPN WhatsApp channel' : 'Chaîne WhatsApp NKC VPN';
  static String get noRechargeYet => isEn
      ? 'No top-up yet.\nChoose a plan to get started.'
      : 'Aucune recharge pour le moment.\nChoisis un forfait pour démarrer.';
  static String get referralBadgeReached => isEn
      ? '1 GB badge: 5 referrals reached!'
      : 'Badge 1 Go : 5 parrainages atteints !';
  static String get enterSponsorCode =>
      isEn ? 'Enter your sponsor code' : 'Entrer le code de ton parrain';
  static String get sponsorCodeHint =>
      isEn ? 'Sponsor token' : 'Token du parrain';
  static String get saveSponsorCode =>
      isEn ? 'Save code' : 'Enregistrer le code';
  static String get sponsorCodeSaved =>
      isEn ? 'Sponsor code saved' : 'Code du parrain enregistré';
  static String get sponsorCodeInvalid =>
      isEn ? 'Enter a valid code different from yours.' : 'Entre un code valide différent du tien.';
  static String get referralBonusReady =>
      isEn ? 'Bonus ready' : 'Bonus disponible';
  static String get getBonus => isEn ? 'Get' : 'Obtenir';
  static String get bonusClaimed => isEn ? 'Bonus obtained' : 'Bonus obtenu';
  static String get localTokens => isEn ? 'Local tokens' : 'Tokens locaux';
  static String get activeUsers => isEn ? 'Active' : 'Actifs';
  static String get activatePlan => isEn ? 'Activate a plan' : 'Activer un forfait';
  static String get userToken => isEn ? 'User token' : 'Token utilisateur';
  static String get revokeToken => isEn ? 'Revoke this token?' : 'Révoquer ce token ?';
  static String get revoke => isEn ? 'Revoke' : 'Révoquer';
  static String get activate => isEn ? 'Activate' : 'Activer';
  static String get adminActions =>
      isEn ? 'Administrator actions' : 'Actions administrateur';
  static String get noLocalToken => isEn ? 'No local token.' : 'Aucun token local.';
  static String get revoked => isEn ? 'REVOKED' : 'RÉVOQUÉ';
  static String get noPlanShort => isEn ? 'No plan' : 'Sans forfait';
  static String get unrevoke => isEn ? 'Lift the revocation' : 'Lever la révocation';
  static String get exportFailed =>
      isEn ? 'Export failed.' : 'Export impossible.';
  static String get tokenBlocked =>
      isEn ? 'The token will be blocked.' : 'Le token sera bloqué.';
  static String get aboutTitle => isEn ? 'About' : 'À propos';
  static String get upToDate => isEn ? 'You are up to date' : 'Tu es à jour';
  static String get later => isEn ? 'Later' : 'Plus tard';
  static String get download => isEn ? 'Download' : 'Télécharger';
  static String get updateAvailable =>
      isEn ? 'Update available' : 'Mise à jour disponible';
  static String get rightsReserved => isEn
      ? '© 2026 NKC VPN — All rights reserved'
      : '© 2026 NKC VPN — Tous droits réservés';

  /// Unit label: GB (EN) / Go (FR)
  static String get dataUnit => isEn ? 'GB' : 'Go';

  /// Format remaining or plan size. High values or unlimited flag → "Unlimited" / "Illimité".
  static String formatGb(double gb, {bool unlimited = false}) {
    if (unlimited || gb >= 500) return S.unlimited;
    final v = gb == gb.roundToDouble() ? gb.toInt().toString() : gb.toStringAsFixed(1);
    return '$v $dataUnit';
  }
}
