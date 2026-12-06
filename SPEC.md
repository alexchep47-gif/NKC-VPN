# NKC VPN — Spécification MVP v1

**Statut :** brouillon à valider avant `/plan`  
**Date :** 2026-12-06  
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

1. Écran de configuration initiale indiquant les paramètres manquants sans faire planter l’application.
2. Possibilité de continuer en mode démo lorsque la configuration réelle est incomplète.
3. Activation d’un token NKC VPN.
4. Affichage du statut du token : actif, expiré, invalide, quota épuisé ou configuration incomplète.
5. Affichage du forfait, quota total, quota restant, date d’expiration, et — si disponible — consommation téléchargement/envoi.
6. Écran principal avec une action de connexion/déconnexion en un tap.
7. Blocage explicite de la connexion réelle si le serveur ou l’API ne sont pas configurés.
8. Écran/lien pour acheter ou renouveler via le canal qui sera défini plus tard.
9. Support et liens légaux à partir des valeurs de configuration.
10. Build Android APK release via GitHub Actions.

### Hors périmètre v1

- Application iPhone native : v2.
- Paiement intégré tant que le choix du fournisseur et de l’API n’est pas confirmé.
- Création automatique réelle de tokens tant que le panel/API n’est pas fourni.
- Connexion à un serveur réel tant que protocole, hôte, port et méthode d’authentification ne sont pas fournis.
- Contournement de facturation opérateur, de restrictions illégales ou de systèmes tiers.
- Collecte non nécessaire de données personnelles.
- Analytics, publicité et relecture de session par défaut.

## 3. Parcours utilisateur principal

### 3.1 Premier lancement

1. L’app charge la configuration depuis `.env`/les valeurs injectées au build.
2. Si des clés manquent, elle affiche : **« Configuration incomplète — il manque : [liste des clés manquantes] »**.
3. Le bouton **« Continuer en mode démo »** reste disponible.
4. Le mode démo permet de parcourir l’interface et d’utiliser un forfait fictif, mais ne simule pas une connexion VPN réelle.

### 3.2 Activation

1. L’utilisateur saisit son token.
2. L’app valide le format localement.
3. Si l’API est configurée, l’app demande l’activation au backend/panel.
4. L’interface affiche le résultat retourné par le serveur sans décider localement d’un quota ou d’une expiration.
5. Si l’API est absente, l’app explique que l’activation réelle est indisponible et propose le mode démo.

### 3.3 Connexion

1. L’utilisateur voit le statut du forfait et le bouton principal **« Se connecter »**.
2. Une connexion réelle n’est autorisée que si la configuration serveur est complète et que le token est valide, actif et non épuisé.
3. Sinon, l’app affiche exactement : **« Connexion bloquée : serveur non configuré. Remplis ton .env »** lorsque la cause est la configuration serveur manquante.
4. Pendant la connexion : état de progression clair.
5. En cas de succès : état connecté, durée/session et données affichées si disponibles.
6. En cas d’échec : message compréhensible, sans exposer de secret ni de détail sensible.
7. L’utilisateur peut se déconnecter en un tap.

## 4. Configuration et secrets

`.env.example` sera commité et contiendra toutes les clés demandées, sans valeur réelle. `.env` sera ignoré par Git et ne sera jamais commité.

Clés prévues :

```text
NKC_SERVER_HOST=[À REMPLIR — IP OU DOMAINE]
NKC_SERVER_PORT=[À REMPLIR]
NKC_PROTOCOL=[À REMPLIR — VLESS / SSH / WireGuard / ...]
NKC_API_BASE_URL=[À REMPLIR — URL PANEL / API TOKEN]
NKC_API_KEY=[À REMPLIR]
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

Aucune clé ne sera écrite en dur dans le code. Les secrets nécessaires au build ou aux appels backend seront configurés dans GitHub Actions Secrets, jamais dans le dépôt.

## 5. Données et confidentialité — décision provisoire

À confirmer avant publication :

- Données nécessaires minimales : token saisi, état d’activation, métadonnées de forfait retournées par le serveur, état de connexion et éventuellement identifiant d’appareil si cette option est retenue.
- Données à ne pas stocker par défaut : mot de passe, numéro de carte, contenu du trafic, historique de navigation, données de sites visités, clé API en clair dans les logs.
- Le stockage local devra être limité aux données nécessaires et protégé par les mécanismes Android appropriés.
- La politique de confidentialité et les CGU restent à créer ou à fournir avant publication : `NKC_PRIVACY_URL` et `NKC_TERMS_URL` sont des placeholders.
- Le serveur décide de l’autorisation, du quota, de l’expiration et de la révocation ; le frontend ne doit jamais être l’autorité métier.

## 6. Architecture fonctionnelle prévue

- **Configuration loader :** lecture, validation et liste des clés manquantes.
- **Mode démo :** données fictives clairement identifiées, sans prétendre être une activation réelle.
- **Token service :** formatage et appel API d’activation.
- **Subscription model :** forfait, quota, quota restant, expiration, statut.
- **VPN service adapter :** abstraction par protocole ; l’implémentation réelle attend la décision de protocole et la validation des plugins compatibles.
- **Connection state machine :** déconnecté, préparation, connexion, connecté, déconnexion, erreur, bloqué.
- **Support/legal links :** générés depuis `.env`.

Le protocole VPN ne sera pas choisi arbitrairement. Le choix déterminera les dépendances Flutter/Android et fera l’objet d’une vérification de compatibilité avant ajout.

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
- `flutter analyze`
- `flutter build apk --release`
- Artifact nommé `NKC-VPN-v1.0.0.apk`
- APK Android ARM64 universel selon la configuration validée
- `.gitignore` incluant `.env`, `*.keystore`, `*.jks`, `build/`, `.dart_tool/`
- `README.md` expliquant configuration, test, push et récupération de l’APK

Un travail ne sera pas déclaré livré avant confirmation explicite d’un build GitHub Actions vert et d’un `flutter analyze` sans erreur.

## 9. Critères d’acceptation de la spec MVP

- [ ] Android v1 et iPhone v2 confirmés.
- [ ] Mode démo fonctionnel sans serveur réel.
- [ ] Configuration incomplète affichée avec la liste des clés manquantes.
- [ ] Connexion réelle bloquée proprement si le serveur n’est pas configuré.
- [ ] Message exact de blocage respecté.
- [ ] Token, quota et expiration affichés sans valeur métier inventée.
- [ ] `.env.example` complet et `.env` ignoré.
- [ ] Aucun secret en dur.
- [ ] Backend/serveur autoritaire pour activation et quota.
- [ ] CI GitHub Actions prévue dès le début.
- [ ] Aucune publication avant vérifications sécurité, légales et build vert.

## 10. Décisions encore nécessaires, non bloquantes pour le mode démo

Les réponses suivantes devront être ajoutées avant la connexion réelle et/ou la publication :

- Protocole, hôte, port, VPS, pays, OS, accès SSH et capacité.
- API/panel d’activation, format de token et règle de changement d’appareil.
- Forfaits, quotas, durées, prix et comportement à quota nul.
- Paiement, support, renouvellement et destination du bouton Acheter.
- Couleurs, logo, slogan et phrase d’accueil.
- Compte Google Play, URL de confidentialité, URL des CGU.
- Politique de stockage des données.
- Dépôt GitHub cible ou compte/organisation propriétaire.

**Prochaine étape autorisée après validation :** `/plan`, découpé en petites tâches, sans encore implémenter plusieurs fonctionnalités à la fois.
