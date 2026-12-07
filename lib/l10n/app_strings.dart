import '../services/settings_store.dart';

/// Chaînes FR/EN selon la langue choisie.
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
  static String get shareWifiTitle =>
      isEn ? 'Share Wi‑Fi connection' : 'Partager la connexion Wi-Fi';
  static String get shareOnLabel => isEn
      ? 'ON — Wi‑Fi / HTTP 44355 / SOCKS 10808'
      : 'ON — Wi-Fi / HTTP 44355 / SOCKS 10808';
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
      ? 'Your plan « $name » ($gb GB) is now active.'
      : 'Ton forfait « $name » ($gb Go) est maintenant actif.';
  static String get noServerData => isEn
      ? 'No live server data yet. Only real local records are shown.'
      : 'Pas encore de données serveur en direct. Seuls les enregistrements locaux réels s’affichent.';
  static String get downloadPdf => isEn ? 'Download PDF' : 'Télécharger PDF';
  static String get downloadImage => isEn ? 'Download image' : 'Télécharger image';
  static String get bandwidthLimit =>
      isEn ? 'Bandwidth limit (Mbps)' : 'Limite de bande passante (Mb/s)';
  static String get unlimitedBw => isEn ? 'Unlimited' : 'Illimitée';
}
