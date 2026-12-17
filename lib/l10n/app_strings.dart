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
  static String get darkMode => isEn ? 'Dark mode' : 'Mode sombre';
  static String get language => isEn ? 'Language' : 'Langue';
  static String get support => isEn ? 'Support' : 'Support';
  static String get about => isEn ? 'About NKC VPN' : 'À propos NKC VPN';
  static String get admin => isEn ? 'Admin' : 'Admin';
  static String get connect => isEn ? 'CONNECT' : 'CONNECTER';
  static String get disconnect => isEn ? 'DISCONNECT' : 'DÉCONNECTER';
  static String get connecting => isEn ? 'Connecting…' : 'Connexion en cours…';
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
  static String get shareWifiTitle =>
      isEn ? 'Share Wi‑Fi connection' : 'Partager la connexion Wi-Fi';
  static String get shareOnLabel => isEn
      ? 'ON — Wi‑Fi / HTTP 44355 / SOCKS 10808'
      : 'ON — Wi-Fi / HTTP 44355 / SOCKS 10808';
  static String get inviteFriend => isEn ? 'Invite a friend' : 'Inviter un ami';

  /// Invitation publique : jamais le token du compte, qui donne accès au forfait.
  static String invitation({required String? referralCode, required String channel}) {
    final hasCode = referralCode != null && referralCode.isNotEmpty;
    final code = !hasCode
        ? ''
        : (isEn ? ' My referral code: $referralCode.' : ' Mon code de parrainage : $referralCode.');
    return isEn
        ? 'Hi! Try NKC VPN — 1 GB free for 24h: https://nkc-vpn.online.$code Channel: $channel'
        : 'Salut ! Teste NKC VPN, 1 Go offert 24 h : https://nkc-vpn.online.$code Chaîne : $channel';
  }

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
  /// Quantité de données lisible : en Mo sous 1 Go, sinon en Go avec deux décimales
  /// au plus, pour que la consommation se voie dès les premiers mégaoctets.
  static String formatGb(double gb, {bool unlimited = false}) {
    if (unlimited || gb >= 500) return S.unlimited;
    if (gb <= 0) return '0 $dataUnit';
    if (gb < 1) return '${(gb * 1024).round()} ${isEn ? 'MB' : 'Mo'}';
    var v = gb.toStringAsFixed(2);
    v = v.replaceFirst(RegExp(r'\.?0+$'), '');
    if (!isEn) v = v.replaceAll('.', ',');
    return '$v $dataUnit';
  }

  /// Débit en Mb/s : « 1 Mb/s », « 0,5 Mb/s ».
  static String formatMbps(double mbps) {
    var v = mbps.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    if (!isEn) v = v.replaceAll('.', ',');
    return '$v Mb/s';
  }
}
