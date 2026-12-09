# Plan d’exécution du backend NKC VPN

Le backend sera réécrit par tranches courtes. Chaque tranche sera testée avant de passer à la suivante. L’API actuelle reste en place jusqu’à la validation de la nouvelle version.

## Tranche 1 — base Python et configuration

Créer `/root/nkc_api/api.py` à partir d’un module autonome avec configuration par variables d’environnement, journalisation filtrée, validation stricte des entrées et SQLite. Ajouter le fichier systemd sans démarrer le service tant que les tests locaux ne passent pas.

Vérifications : compilation Python, initialisation SQLite, absence de secrets dans le code et réponses d’erreur stables.

## Tranche 2 — activation et état du forfait

Implémenter `GET /health`, `POST /activate` et `GET /status`. Ajouter la normalisation du format `NKC-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`, les états `active`, `expired`, `quota_exhausted` et `invalid`, ainsi que le calcul serveur du quota restant.

Vérifications : token inconnu, token mal formé, activation valide, répétition d’activation, expiration et quota nul.

## Tranche 3 — administration

Implémenter l’authentification administrateur avec hash de mot de passe et JWT signé. Ajouter l’activation, la révocation, les listes paginées, l’historique et les statistiques. Les journaux ne contiennent jamais le token en clair ni le JWT.

Vérifications : accès sans JWT, JWT invalide, activation administrateur, révocation et expiration de session.

## Tranche 4 — WireGuard

Raccorder uniquement la partie publique nécessaire à WireGuard. Vérifier l’état de l’interface et enregistrer les pairs sans exposer de clé privée. Ne pas modifier les paramètres WireGuard fournis par l’utilisateur.

Vérifications : interface absente, pair invalide, adresse déjà utilisée et réponse sans champ `privateKey`.

## Tranche 5 — service et reverse proxy

Créer le service systemd `nkc-vpn-api` sur `127.0.0.1:8000`. Vérifier la configuration Nginx existante, la remplacer seulement si nécessaire, puis configurer `nkcvpn.duckdns.org` en HTTPS avec certificat Let’s Encrypt.

Vérifications : démarrage après redémarrage, `curl` local, `curl` HTTPS, statut systemd, logs sans secrets et conservation d’une sauvegarde avant modification.

## Tranche 6 — intégration dépôt et application

Ajouter les contrats ou tests nécessaires dans le dépôt Flutter sans mettre de clé serveur dans Git. Mettre à jour `.env.example` uniquement avec des placeholders. Exécuter les tests Flutter, `flutter analyze` et le build GitHub Actions.

Le dépôt ne sera pas déclaré livré tant que le workflow GitHub Actions n’est pas vert.

## Ordre `/build > /test > /review > /ship`

Pour chaque tranche :

1. écrire uniquement les fichiers de la tranche ;
2. exécuter les tests ciblés ;
3. relire la sécurité et les changements ;
4. conserver une sauvegarde avant tout déploiement ;
5. déployer seulement après validation ;
6. contrôler le résultat réel ;
7. arrêter si une vérification échoue.

## Retour arrière

Avant la première écriture sur le VPS, sauvegarder l’API, la base SQLite, le fichier systemd et la configuration Nginx. En cas d’échec, arrêter la nouvelle unité, restaurer les fichiers sauvegardés et redémarrer le service précédent. Aucune suppression irréversible ne sera exécutée pendant la migration.

## Première tâche de build

Commencer par écrire et tester la base de l’API dans un répertoire de travail isolé. La nouvelle version ne sera pas encore installée sur le VPS. La tranche s’arrête après les tests unitaires de configuration, de validation de token et de calcul du quota.
