import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isEn = S.isEn;
    final body = isEn
        ? '''
These Terms of Use govern your use of the NKC VPN application (“the App”), operated by the NKC Team.

1. Service
NKC VPN provides limited data access via plans sold or activated by authorised administrators. Connection quality depends on your network and available capacity.

2. Account & token
Each installation is identified by a personal token. You must not share, sell or misuse your token. Administrators may activate, limit bandwidth or revoke a token in case of abuse.

3. Acceptable use
You agree not to use the App for illegal activity, network attacks, spam, or redistribution of the service beyond the sharing features provided in the App.

4. Plans & payments
Paid plans are confirmed after payment verification by an administrator. Free or promotional quotas may be limited in time and volume. Unused data is not refundable unless required by law.

5. Availability
The service is provided “as is”. NKC Team may suspend or modify features for maintenance or security without prior notice when reasonably necessary.

6. Liability
To the fullest extent permitted by law, NKC Team is not liable for indirect damages, loss of data, or interruption of third-party services.

7. Changes
These terms may be updated in the App. Continued use after an update constitutes acceptance.

8. Contact
For support, use the in-app Support section (WhatsApp channel and admins).

Last updated: December 2026.
'''
        : '''
Les présentes Conditions d’utilisation régissent l’usage de l’application NKC VPN (« l’App »), éditée par l’équipe NKC.

1. Service
NKC VPN fournit un accès data limité via des forfaits vendus ou activés par des administrateurs autorisés. La qualité de connexion dépend de ton réseau et de la capacité disponible.

2. Compte et token
Chaque installation est identifiée par un token personnel. Tu ne dois ni le vendre ni l’utiliser de façon abusive. Les administrateurs peuvent activer, limiter la bande passante ou révoquer un token en cas d’abus.

3. Usage acceptable
Il est interdit d’utiliser l’App pour des activités illégales, des attaques réseau, du spam, ou pour redistribuer le service hors des fonctions de partage prévues dans l’App.

4. Forfaits et paiements
Les forfaits payants sont confirmés après vérification du paiement par un administrateur. Les quotas gratuits ou promotionnels peuvent être limités en durée et en volume. Les données non utilisées ne sont pas remboursables, sauf obligation légale.

5. Disponibilité
Le service est fourni « en l’état ». L’équipe NKC peut suspendre ou modifier des fonctions pour maintenance ou sécurité lorsque c’est raisonnablement nécessaire.

6. Responsabilité
Dans les limites autorisées par la loi, l’équipe NKC n’est pas responsable des dommages indirects, pertes de données ou interruptions de services tiers.

7. Modifications
Ces conditions peuvent être mises à jour dans l’App. Continuer à utiliser l’App après une mise à jour vaut acceptation.

8. Contact
Pour le support, utilise la section Support de l’App (chaîne WhatsApp et admins).

Dernière mise à jour : décembre 2026.
''';

    return _LegalScaffold(
      title: S.terms,
      body: body.trim(),
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isEn = S.isEn;
    final body = isEn
        ? '''
This Privacy Policy explains how NKC VPN handles information on your device.

1. Data we process on device
• Your local token and plan status (remaining GB, expiry)
• App preferences (language, theme, share toggle)
• Local referral counter and recharge history stored on the device
• Optional local admin registry of tokens activated on the same device

2. What we do not collect by default
• We do not sell your personal data.
• We do not log your browsing content in the App UI.
• No advertising SDK is embedded in the current client.

3. Notifications
Local notifications may inform you about connection status, quota, plan expiry, activation by an administrator, and available updates.

4. Sharing features
If you enable connection sharing, configuration details (local IP, ports) stay on your device to help you set up other devices on your hotspot.

5. Payments
Payments are handled outside the App (e.g. messaging with admins). Screenshots you send to admins are under your control.

6. Security
Protect your phone with a lock screen. Do not publish your token.

7. Your choices
You can clear App data in Android settings to remove local records. Contact support via the in-app Support screen for assistance.

8. Updates
This policy may be updated inside the App.

Last updated: December 2026.
'''
        : '''
La présente Politique de confidentialité explique comment NKC VPN traite les informations sur ton appareil.

1. Données traitées sur l’appareil
• Ton token local et l’état du forfait (Go restants, expiration)
• Préférences (langue, thème, partage)
• Compteur de parrainage et historique de recharges stockés localement
• Éventuel registre admin local des tokens activés sur le même appareil

2. Ce que nous ne collectons pas par défaut
• Nous ne vendons pas tes données personnelles.
• L’App n’enregistre pas le contenu de ta navigation dans l’interface.
• Aucun SDK publicitaire n’est intégré dans le client actuel.

3. Notifications
Des notifications locales peuvent t’informer sur la connexion, le quota, l’expiration, l’activation par un administrateur et les mises à jour.

4. Partage de connexion
Si tu actives le partage, les détails de configuration (IP locale, ports) restent sur ton appareil pour t’aider à configurer d’autres appareils sur ton point d’accès.

5. Paiements
Les paiements se font hors App (ex. messagerie avec les admins). Les captures que tu envoies restent sous ton contrôle.

6. Sécurité
Protège ton téléphone par un verrouillage. Ne publie pas ton token.

7. Tes choix
Tu peux effacer les données de l’App dans les réglages Android pour supprimer les enregistrements locaux. Contacte le support via l’écran Support de l’App.

8. Mises à jour
Cette politique peut être mise à jour dans l’App.

Dernière mise à jour : décembre 2026.
''';

    return _LegalScaffold(
      title: S.privacy,
      body: body.trim(),
    );
  }
}

class _LegalScaffold extends StatelessWidget {
  const _LegalScaffold({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    return Scaffold(
      appBar: AppBar(
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Text(
          body,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: isDark ? Colors.white70 : kNightBlue.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}
