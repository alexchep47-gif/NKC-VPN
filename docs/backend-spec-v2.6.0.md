# Spécification du backend NKC VPN — compatibilité v2.6.0

## Objectif

Le backend fournit l’activation des tokens NKC VPN et l’état du forfait affiché par l’application Android. Le serveur décide toujours de la validité du token, de l’expiration et du quota. L’application ne reçoit jamais de clé privée WireGuard.

La version `v2.6.0` ne contient pas de backend Python. Elle contient un client HTTP qui appelle `POST /activate` en HTTPS avec `{"token":"..."}`. Cette spécification définit donc un backend neuf compatible avec ce contrat, au lieu de recopier l’API actuellement présente sur le VPS.

## Contraintes non négociables

- WireGuard est le seul protocole utilisé par l’application v1.
- VLESS reste hors du parcours de l’application.
- Les secrets restent dans l’environnement du serveur et ne sont jamais commités.
- La clé privée WireGuard du serveur reste uniquement sur le VPS.
- La clé privée WireGuard du client est générée et conservée sur le téléphone.
- Les tokens sont normalisés en majuscules et suivent le format `NKC-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`.
- Une requête invalide ne révèle pas si un token existe.
- Les erreurs de service sont journalisées sans token complet, mot de passe, clé privée ni secret JWT.
- Une base SQLite est utilisée avec écritures atomiques et index sur token, statut et expiration.

## Contrat public

### `GET /health`

Réponse `200` :

```json
{"ok":true,"service":"nkc-vpn-api","protocol":"wireguard"}
```

Cette route ne révèle aucune configuration secrète.

### `POST /activate`

En-têtes : `Accept: application/json`, `Content-Type: application/json`. La clé API serveur, si elle est configurée, est fournie en `Authorization: Bearer ...`.

Requête :

```json
{"token":"NKC-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX"}
```

Réponse `200` pour un forfait actif :

```json
{
  "ok": true,
  "token": "NKC-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX",
  "status": "active",
  "planName": "Nom du forfait",
  "totalGb": 10.0,
  "usedGb": 1.25,
  "remainingGb": 8.75,
  "expiresAt": "2030-01-31T23:59:59+00:00",
  "wireguard": {
    "protocol": "wireguard",
    "serverHost": "[valeur serveur injectée côté déploiement]",
    "serverPort": 51820,
    "clientAddress": "10.0.0.x/32",
    "serverPublicKey": "[clé publique serveur]",
    "dns": ["1.1.1.1", "8.8.8.8"],
    "mtu": 1280,
    "allowedIps": ["0.0.0.0/0"],
    "persistentKeepalive": 25
  }
}
```

Le serveur ne renvoie jamais `privateKey` dans cette réponse. La création et l’enregistrement de la paire de clés cliente seront traités dans une tranche séparée quand l’intégration Android native sera prête.

Réponses d’état :

- `400` : format de token invalide.
- `401` : clé API manquante ou invalide lorsqu’elle est activée.
- `404` : token inconnu.
- `409` : token déjà lié à un autre appareil, si la limitation appareil est activée.
- `410` : token expiré ou quota épuisé.
- `429` : trop de requêtes.
- `503` : service WireGuard indisponible.

Le corps d’erreur reste stable :

```json
{"ok":false,"status":"expired","message":"Forfait expiré"}
```

Les valeurs possibles de `status` sont `invalid`, `active`, `expired` et `quota_exhausted`.

### `GET /status?token=...`

Retourne le même état métier que `/activate` sans renouveler ni modifier le forfait. Cette route sert à la synchronisation périodique de l’accueil.

## Administration

Toutes les routes d’administration exigent un JWT signé avec un secret présent uniquement dans l’environnement du serveur.

- `POST /admin/login` : ouverture de session administrateur.
- `POST /admin/activate` : création ou activation d’un token avec nom, quota en Go, durée en jours et prix facultatif.
- `POST /admin/revoke` : révocation immédiate d’un token.
- `GET /admin/tokens` : liste paginée et anonymisée des tokens.
- `GET /admin/historique` : historique paginé des activations et révocations.
- `GET /admin/stats` : compteurs d’activité sans secret.

Les mots de passe administrateur sont stockés sous forme de hash. Aucun mot de passe administrateur ni token JWT ne figure dans le dépôt.

## Règles métier

Un token actif possède un forfait, une date d’activation, une date d’expiration et un quota total. Le quota restant est calculé côté serveur à partir de la consommation enregistrée. À zéro Go, le statut devient `quota_exhausted`. Après la date d’expiration, le statut devient `expired`.

Une activation répétée du même token ne crée pas de second forfait. Elle retourne l’état actuel, sauf si l’administrateur a révoqué le token.

Les unités de quota sont des Go décimaux. Les valeurs négatives, infinies et excessivement grandes sont refusées. Les dates sont stockées et renvoyées en UTC au format ISO 8601.

## Persistance minimale

La base contient au minimum :

- `tokens` : token haché, empreinte affichable, plan, quota, consommation, dates, statut, adresse WireGuard et clé publique cliente si fournie.
- `usage_events` : volume montant, volume descendant, source, date et token haché.
- `admin_events` : action, administrateur, résultat, date et métadonnées non sensibles.

Le token en clair n’est pas conservé dans les journaux. Les sauvegardes SQLite doivent être protégées par les permissions du compte de service.

## Déploiement attendu

- Code : `/root/nkc_api/api.py`.
- Environnement : fichier root-only hors Git.
- Processus : service systemd `nkc-vpn-api` sur `127.0.0.1:8000`.
- HTTPS : Nginx pour `nkcvpn.duckdns.org`, certificat fourni par Let’s Encrypt.
- Le déploiement commence par une copie de sauvegarde et une validation syntaxique.
- Le service existant ne sera arrêté qu’après validation de la nouvelle application et de Nginx.

## Critères d’acceptation

1. `python -m py_compile` réussit.
2. Les tests API couvrent santé, format de token, activation, expiration, quota, révocation et accès administrateur.
3. `GET /health` répond sur localhost.
4. `POST /activate` accepte le format attendu par `ActivationApiClient`.
5. Aucune clé privée ni valeur secrète n’apparaît dans les réponses, les logs ou Git.
6. Le workflow GitHub Actions de l’application reste vert après toute modification du dépôt.
7. Le déploiement réel est déclaré terminé uniquement après vérification HTTPS sur `nkcvpn.duckdns.org`.
