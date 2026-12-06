# NKC VPN

Client Android NKC VPN pour activer un accès vendu par token, consulter son forfait et son quota, puis se connecter aux serveurs NKC VPN lorsque la configuration serveur sera fournie.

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

## GitHub

Crée un dépôt privé ou public nommé `NKC-VPN`, avec la branche par défaut `main`, puis connecte ce dossier :

```bash
git init -b main
git remote add origin https://github.com/<TON_COMPTE_GITHUB>/NKC-VPN.git
git add .
git commit -m "Initial NKC VPN Android app"
git push -u origin main
```

Ne remplace pas `<TON_COMPTE_GITHUB>` par une valeur inventée. Utilise ton compte ou ton organisation réelle.

Le workflow `.github/workflows/build.yml` se déclenche à chaque push sur `main`. Il exécute :

1. checkout ;
2. Flutter stable ;
3. `flutter pub get` ;
4. génération de la configuration placeholder ;
5. `flutter analyze` ;
6. `flutter test` ;
7. `flutter build apk --release` ;
8. téléversement de l’artifact `NKC-VPN-v1.0.0.apk`.

## Télécharger l’APK

Après le push :

1. ouvre l’onglet **Actions** du dépôt GitHub ;
2. ouvre le workflow **Build NKC VPN Android** ;
3. sélectionne l’exécution liée au commit ;
4. vérifie que le workflow est vert ;
5. dans **Artifacts**, télécharge `NKC-VPN-v1.0.0.apk`.

Un workflow rouge signifie que la tâche n’est pas terminée. Copie le nom de l’étape rouge et son erreur pour permettre la correction.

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
