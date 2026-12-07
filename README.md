# NKC VPN

Client Android NKC VPN pour activer un accès vendu par token, consulter son forfait et son quota, puis se connecter aux serveurs NKC VPN lorsque la configuration serveur sera fournie.

**Version actuelle : 2.3.1** · [Télécharger la dernière release](https://github.com/alexchep47-gif/NKC-VPN/releases/latest) · [Dépôt GitHub](https://github.com/alexchep47-gif/NKC-VPN)

La v1 cible Android. La v2 iPhone n’est pas incluse dans ce dépôt.

## État actuel

L’application contient le mode démo, la configuration par `.env`, les modèles token/forfait/quota, l’écran d’activation, l’abstraction API, l’abstraction VPN et les protections de session. La connexion réelle reste désactivée tant que le protocole, le serveur et le contrat API ne sont pas fournis.

Le serveur doit rester l’autorité pour l’activation, le quota, l’expiration et la révocation. L’application ne contourne aucun système de facturation opérateur.

## Configuration locale

Copie le modèle sans partager tes secrets :

```bash
cp .env.example .env
```

Remplis ensuite les valeurs dans `.env`. Le fichier `.env` est ignoré par Git et ne doit jamais être commité, envoyé dans le chat ou publié.

Génère la configuration Dart avant d’analyser ou de lancer l’application :

```bash
dart run tool/generate_config.dart
```

Sans `.env`, le générateur produit uniquement des placeholders et l’application reste utilisable en mode démo. La configuration générée est ignorée par Git.

## Vérifications locales

Avec Flutter stable installé :

```bash
flutter pub get
dart run tool/generate_config.dart
flutter analyze
flutter test
flutter build apk --release
```

Le VPN réel ne doit pas être déclaré fonctionnel si le protocole et le serveur ne sont pas configurés.

## GitHub et publication

- Dépôt : https://github.com/alexchep47-gif/NKC-VPN
- Releases Android : https://github.com/alexchep47-gif/NKC-VPN/releases/latest
- Version préparée : `2.3.1` (build `27`)

Le workflow `.github/workflows/build.yml` vérifie les pull requests et les pushes sur `main` avec Flutter stable, `flutter analyze`, `flutter test` et un build APK release. À la fusion sur `main`, il publie la release GitHub `v2.3.1` avec `NKC-VPN-v2.3.1.apk`. Vérifie que l'exécution Actions est verte avant de distribuer l'APK.

## Télécharger l’APK

Après publication, ouvre [la dernière release](https://github.com/alexchep47-gif/NKC-VPN/releases/latest) et télécharge `NKC-VPN-v2.3.1.apk`. L’artifact temporaire du workflow est nommé `NKC-VPN-v2.3.1`.

Ce dépôt ne publie pas de site web : l’URL GitHub Pages `https://alexchep47-gif.github.io/NKC-VPN/` répond actuellement 404. Le dépôt et la page Releases ci-dessus sont les liens publics disponibles.

## Secrets GitHub Actions

Aucune clé réelle n’est actuellement nécessaire au workflow de démonstration. Lorsque l’API réelle sera prête et qu’une valeur devra être injectée dans GitHub Actions :

1. ouvre **Settings > Secrets and variables > Actions** ;
2. clique sur **New repository secret** ;
3. utilise le nom exact communiqué pour la clé ;
4. colle la valeur uniquement dans le champ Secret ;
5. ne mets jamais cette valeur dans le YAML, le code ou un commit.

## Données et sécurité

La session est conservée uniquement en mémoire pour le moment. Aucun mot de passe, numéro de carte, historique de navigation, contenu de trafic ou clé API n’est écrit dans les logs. Voir [`docs/DATA_HANDLING.md`](docs/DATA_HANDLING.md).

## Sources de configuration

Les clés prévues sont documentées dans [`.env.example`](.env.example). Les valeurs inconnues restent `[À REMPLIR]` et bloquent uniquement la fonction qui en dépend.

## Codes administrateur

Les deux codes administrateur ont été renouvelés pour la version 2.3.1. Les codes en clair ne sont pas publiés dans ce README; seules leurs empreintes SHA-256 sont stockées dans le code. Le tableau de bord utilise des statistiques de démonstration locales : ce verrou côté client ne remplace pas une authentification et une autorisation côté serveur.

## Site et releases

Ce dépôt contient une application Android et ne publie pas de site web. La page publique du projet est [NKC-VPN sur GitHub](https://github.com/alexchep47-gif/NKC-VPN); les versions Android sont disponibles dans [Releases](https://github.com/alexchep47-gif/NKC-VPN/releases/latest).
