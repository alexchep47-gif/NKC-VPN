# NKC VPN — Migration Xray depuis la release v2.5.9

**Statut :** implémentation en cours; build Android et VPS non validés
**Base :** release Android v2.5.9 (`2.5.9+39`) sans backend
**Plateforme v1 :** Android  
**Plateforme v2 :** iPhone  
**Identité :** NKC VPN uniquement — aucune reprise de nom, logo, texte, couleur ou identité d’une autre application.

## 1. Problème et utilisateur cible

**Problème :** permettre à un client ayant acheté un accès légal aux serveurs NKC VPN d’activer son forfait avec un token, de voir son quota et son expiration, puis de se connecter en un geste.

**Utilisateur v1 :** client NKC VPN sur Android, possédant ou venant de recevoir un token vendu par NKC VPN.

**Action principale :** entrer/activer un token, puis démarrer ou arrêter la connexion VPN en un tap.

**Promesse produit :** accès simple et transparent à ses propres serveurs VPN, avec affichage du forfait, du quota restant et de la date d’expiration.

## 2. Périmètre v1

### Inclus

1. Sessions client Android JWT liées à un appareil.
2. Forfaits, quotas, débits, expiration et révocation gérés par le serveur.
3. Administration à deux identifiants indépendants, avec activation et réinitialisation d’appareil.
4. Tunnel Android Xray VLESS + REALITY via libXray.
5. Comptage de trafic serveur à une fréquence choisie par les administrateurs.
6. CI stricte pour analyse, tests et APK candidat, sans publication automatique.

### Hors périmètre v1

- Application iPhone native : v2.
- Paiement intégré tant que le choix du fournisseur et de l’API n’est pas confirmé.
- Paiement intégré; les clients contactent l’un des deux administrateurs pour le paiement.
- Déploiement ou modification du VPS avant vérification de son état et de ses dépendances.
- Contournement de facturation opérateur, de restrictions illégales ou de systèmes tiers.
- Collecte non nécessaire de données personnelles.
- Analytics, publicité et relecture de session par défaut.

## 3. Parcours utilisateur principal

### 3.1 Premier lancement

1. L’app lit l’URL publique de l’API et crée une session avec le token du compte et un identifiant d’appareil persistant.
2. Si l’API est injoignable, l’utilisateur peut consulter l’interface, mais aucun droit local ne remplace le statut serveur.
3. Le serveur applique la liaison à un seul appareil et renvoie les droits du forfait.

### 3.2 Activation

1. L’application crée ou reprend le token du compte et l’envoie au backend pour ouvrir sa session.
2. L’utilisateur choisit un forfait et contacte l’un des administrateurs pour le paiement Orange ou MTN Mobile Money.
3. L’administrateur valide le paiement et active le forfait depuis le tableau de bord serveur.
4. L’interface affiche le résultat de `/v1/me` sans décider localement d’un quota, d’un débit ou d’une expiration.

### 3.3 Connexion

1. L’utilisateur voit le statut du forfait et le bouton principal **« Se connecter »**.
2. Une connexion réelle n’est autorisée que si le serveur confirme un forfait actif et fournit un profil VLESS + REALITY.
3. L’application utilise le réseau data opérateur ou Wi‑Fi déjà disponible. Elle ne crée pas de service cellulaire et ne contourne pas la facturation ou les restrictions de l’opérateur.
4. Pendant la connexion : état de progression clair.
5. En cas de succès : état connecté, durée/session et données affichées si disponibles.
6. En cas d’échec : message compréhensible, sans exposer de secret ni de détail sensible.
7. L’utilisateur peut se déconnecter en un tap.

## 4. Configuration et secrets

Les secrets du backend restent dans l’environnement privé du serveur et ne sont jamais compilés dans l’application. L’app Android ne contient aucune clé API partagée; elle utilise une session Bearer courte obtenue après authentification du compte.

Clés prévues :

```text
NKC_SERVER_HOST=[À REMPLIR — IP OU DOMAINE]
NKC_SERVER_PORT=[À REMPLIR]
NKC_VPN_PROTOCOL=vless-reality
NKC_API_BASE_URL=[URL HTTPS PUBLIQUE DE L’API]
NKC_WHATSAPP_NUMBER=[À REMPLIR]
NKC_WHATSAPP_LINK=[À REMPLIR]
NKC_PLAN_1_NAME=[À REMPLIR]
NKC_PLAN_1_GB=[À REMPLIR]
NKC_PLAN_1_DAYS=[À REMPLIR]
NKC_PLAN_1_PRICE_FCFA=[À REMPLIR]
NKC_PLAN_2_NAME=[À REMPLIR]
NKC_PLAN_2_GB=[À REMPLIR]
NKC_PLAN_2_DAYS=[À REMPLIR]
NKC_PLAN_2_PRICE_FCFA=[À REMPLIR]
NKC_PLAN_3_NAME=[À REMPLIR]
NKC_PLAN_3_GB=[À REMPLIR]
NKC_PLAN_3_DAYS=[À REMPLIR]
NKC_PLAN_3_PRICE_FCFA=[À REMPLIR]
NKC_SUPPORT_EMAIL=[À REMPLIR]
NKC_PRIVACY_URL=[À REMPLIR]
NKC_TERMS_URL=[À REMPLIR]
```

Les paramètres privés Xray, la clé JWT et les identifiants administrateur sont configurés uniquement sur le serveur. La CI télécharge l’AAR public officiel libXray et vérifie son empreinte; elle ne reçoit pas de secret applicatif.

## 5. Données et confidentialité — décision provisoire

À confirmer avant publication :

- Données nécessaires minimales : token du compte, identifiant d’appareil pseudonyme, état d’activation, métadonnées de forfait et état de connexion.
- Données à ne pas stocker : mot de passe administrateur, données de paiement, contenu du trafic, historique de navigation ou sites visités.
- Le token du compte et l’identifiant d’appareil doivent être conservés dans un stockage Android protégé; le JWT administrateur reste en mémoire et expire côté serveur.
- La politique de confidentialité et les CGU restent à créer ou à fournir avant publication : `NKC_PRIVACY_URL` et `NKC_TERMS_URL` sont des placeholders.
- Le serveur décide de l’autorisation, du quota, de l’expiration et de la révocation ; le frontend ne doit jamais être l’autorité métier.

## 6. Architecture fonctionnelle prévue

- **Session client :** création ou renouvellement d’un JWT client, lié à un appareil.
- **Droits :** source serveur pour les forfaits, quotas, expiration, révocation et débit.
- **Subscription model :** forfait, quota, quota restant, expiration, statut.
- **VPN service Android :** TUN via `VpnService`, tunnel Xray VLESS + REALITY via libXray.
- **Connection state machine :** déconnecté, préparation, connexion, connecté, déconnexion, erreur, bloqué.
- **Support/legal links :** générés depuis `.env`.

La connexion utilise la data cellulaire ou le Wi‑Fi que le téléphone possède déjà. Les forfaits sont comptés côté serveur à la fréquence réglée par un administrateur.

## 7. Design produit provisoire

- Identité originale NKC VPN à définir.
- Couleurs, logo, slogan et phrase d’accueil : `[À REMPLIR — À FOURNIR PLUS TARD]`.
- Interface sobre, lisible, accessible, avec une action principale par écran.
- Hiérarchie prioritaire : statut de connexion → quota restant → expiration → action principale.
- Aucun visuel, texte ou style copié d’une autre app VPN.
- Les écrans de démo afficheront clairement **Mode démo**.

## 8. CI/CD obligatoire

Le dépôt cible sera `NKC-VPN`, branche `main`, avec :

- `.github/workflows/build.yml`
- Flutter stable
- `flutter pub get`
- `flutter analyze` sans erreur
- tests Flutter
- téléchargement de l’AAR libXray officiel avec vérification SHA-256
- `flutter build apk --release`
- Artifact candidat non publié automatiquement
- APK Android ARM64 universel selon la configuration validée
- `.gitignore` incluant `.env`, `*.keystore`, `*.jks`, `build/`, `.dart_tool/`
- `README.md` expliquant configuration, test, push et récupération de l’APK

Une release publique n’est créée qu’après les validations et une décision explicite de publication. Aucun workflow ne republie le tag historique `v2.5.9`.

## 9. Critères d’acceptation de la migration

- [ ] Les tests backend et Flutter passent en CI.
- [ ] Le build Android inclut l’AAR officiel dont le SHA-256 est vérifié.
- [ ] Le service Android Kotlin compile avec les quatre ABI de libXray.
- [ ] Le tunnel fonctionne sur un appareil physique en Wi‑Fi et en data Orange/MTN.
- [ ] Le VPS est inspecté en lecture seule avant toute proposition de déploiement.
- [ ] Aucune publication n’a lieu avant les validations et décision explicite.

## 10. Éléments de déploiement encore à valider

Les paramètres réels du serveur doivent être examinés après comparaison de son empreinte SSH :

- Empreinte SSH publique, OS du VPS et services déjà installés.
- Configuration Xray, domaine REALITY, certificat/API et routage de trafic.
- Interfaces réseau réelles nécessaires au limiteur de débit.
- Validation Flutter/Gradle et test du tunnel sur téléphone Android.
- Mise à jour de la politique de confidentialité avant publication.
