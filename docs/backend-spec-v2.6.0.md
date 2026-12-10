# Spécification backend NKC VPN — VLESS/Reality

## Transport

Le service réseau utilisateur reste VLESS/Reality via Xray sur le port 443. L’API NKC utilise HTTPS sur `https://nkcvpn.duckdns.org:8443` et ne sert pas de configuration de tunnel dans ses réponses.

## Routes publiques

- `GET /health` retourne l’état du service.
- `POST /activate` reçoit `{ "token": "NKC-...." }`.
- `GET /status?token=NKC-....` retourne l’offre, le quota, l’expiration et le statut.

Les routes `/activate` et `/status` exigent `Authorization: Bearer <NKC_API_KEY>` lorsque la clé est activée.

## Routes d’administration

L’administration expose la connexion JWT, l’activation et la révocation des tokens, la liste des tokens, l’historique et les statistiques. Les événements d’administration sont conservés dans SQLite.

## États

- `active` : l’offre peut être utilisée.
- `expired` : la date d’expiration est passée.
- `quota_exhausted` : le quota est épuisé.
- `revoked` : le token a été révoqué.
- `invalid` ou `409` : le token est inconnu ou n’a pas encore été activé.

Aucune route ne crée, ne supprime ou ne retourne de pair ou de clé de tunnel.
