# NKC VPN — Plan d’implémentation incrémental

**Base :** `SPEC.md`  
**Méthode :** `/spec → /plan → /build → /test → /review → /ship`  
**Règle :** une seule tâche de build à la fois ; aucune tâche n’est considérée comme livrée sans preuve GitHub Actions verte.

## Ordre général

### Tâche 1 — Initialiser le squelette Flutter Android

Créer la structure Flutter propre pour Android v1, avec une app qui démarre et un écran minimal NKC VPN.

**Sorties :**

- `pubspec.yaml`
- `lib/main.dart`
- structure `lib/`
- configuration Android compatible Flutter stable
- test de démarrage minimal

**Validation :** `flutter pub get`, `flutter analyze`, tests Flutter.

### Tâche 2 — Ajouter la configuration `.env` sans connexion réelle

Mettre en place le chargement des variables de configuration, la liste des clés manquantes et le mode démo.

**Sorties :**

- `.env.example` complet
- `.env` ignoré
- configuration centralisée
- écran « Configuration incomplète — il manque : ... »
- bouton « Continuer en mode démo »
- aucun secret en dur

**Validation :** tests de configuration complète, incomplète et mode démo.

### Tâche 3 — Construire le modèle forfait/token

Créer les modèles et états métier sans brancher de serveur réel.

**Sorties :**

- token
- forfait
- quota total/restant
- expiration
- statuts actif, expiré, invalide, quota épuisé
- données fictives explicites en mode démo

**Validation :** tests unitaires des états et règles de présentation.

### Tâche 4 — Construire les écrans principaux NKC VPN

Créer l’interface Android originale avec une action principale claire par écran.

**Sorties :**

- accueil/configuration
- activation du token
- tableau de bord du forfait
- état de connexion
- support et liens légaux depuis la configuration
- identité NKC VPN provisoire sans copie d’une autre marque

**Validation :** tests widget et vérification des états vide, démo, actif, expiré et erreur.

### Tâche 5 — Ajouter l’abstraction de service d’activation

Créer l’interface entre l’app et l’API sans inventer d’URL ni de protocole.

**Sorties :**

- client API isolé
- gestion des erreurs réseau
- aucune API appelée si l’URL n’est pas configurée
- messages utilisateur compréhensibles

**Validation :** tests avec faux client, réponse valide, réponse invalide et erreur réseau.

### Tâche 6 — Décider et intégrer le protocole VPN réel

Cette tâche reste bloquée jusqu’à réception du protocole, de l’hôte, du port et de la méthode d’accès. Le package Flutter/Android sera vérifié sur pub.dev avant ajout.

**Sorties conditionnelles :**

- adaptateur du protocole choisi
- permissions Android minimales
- connexion réelle contrôlée par le backend et la configuration
- déconnexion propre

**Validation :** test sur environnement contrôlé, jamais avec une fausse réussite.

### Tâche 7 — Renforcer stockage local et sécurité

Protéger les données nécessaires et éviter toute fuite dans les logs.

**Sorties :**

- stockage minimal
- secrets exclus des logs
- nettoyage lors de la déconnexion ou révocation selon la politique retenue
- documentation des données stockées

**Validation :** revue sécurité et tests de non-exposition.

### Tâche 8 — Ajouter GitHub Actions et documentation

Mettre en place la preuve de build dès que le squelette existe.

**Sorties :**

- `.github/workflows/build.yml`
- `.gitignore`
- `README.md`
- build release APK
- artifact `NKC-VPN-v1.0.0.apk`

**Validation bloquante :** `flutter analyze` sans erreur et workflow GitHub Actions vert.

### Tâche 9 — Tests, review et simplification

Exécuter `/test`, puis `/review` : code, accessibilité, erreurs, sécurité, mode démo et cohérence produit.

**Validation :** tous les tests passent, aucune faille critique ouverte, aucune valeur inventée.

### Tâche 10 — Préparation ship Android

Préparer la checklist de publication sans publier tant que les informations légales, la politique de confidentialité, le compte Play et les tests réels ne sont pas fournis.

**Validation :** build vert, checklist légale complétée, test interne possible, rollback/documentation prêts.

## Portes de qualité

1. **Avant chaque ajout de package :** vérifier maintenance, null-safety, Dart 3.x, Flutter 3.x et compatibilité Android.
2. **Frontend :** n’autorise jamais localement une activation, un quota ou une expiration ; le serveur reste l’autorité.
3. **Configuration incomplète :** l’app doit rester navigable en mode démo.
4. **Connexion réelle :** interdite tant que serveur, protocole et API ne sont pas configurés.
5. **Secrets :** jamais dans le code, les logs, les commits ou le workflow en clair.
6. **Analyse :** `flutter analyze` doit être sans erreur avant toute livraison.
7. **CI :** un build GitHub Actions rouge signifie que la tâche n’est pas terminée.
8. **Publication :** aucune affirmation de livraison finale sans build GitHub Actions vert confirmé par l’utilisateur.

## Première tâche à exécuter après validation du plan

**Tâche 1 uniquement :** initialiser le squelette Flutter Android et produire un premier commit de travail local avec l’écran minimal NKC VPN. Ensuite, exécuter les vérifications locales disponibles et fournir les fichiers à pousser sur GitHub.

Le build GitHub Actions sera déclenché dès que le dépôt GitHub cible sera connu et que le workflow aura été ajouté.
