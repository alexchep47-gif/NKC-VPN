# Plan backend NKC VPN — VLESS/Reality

Le backend NKC gère les tokens, les forfaits, les quotas, l’activation administrateur et l’état exposé à l’application Android. Le transport VPN reste VLESS/Reality via Xray sur le port 443. L’API de gestion reste publiée séparément en HTTPS sur le port 8443.

## Périmètre

Les routes publiques sont `/health`, `/activate` et `/status`. Les routes d’administration sont `/admin/login`, `/admin/activate`, `/admin/revoke`, `/admin/tokens`, `/admin/historique` et `/admin/stats`.

Le serveur décide de la validité du token, de l’expiration et du quota. L’application ne reçoit aucun secret serveur et ne modifie pas la base des forfaits directement.

## Sécurité

L’API exige la clé Bearer configurée côté serveur. L’administration utilise une session JWT. Le reverse proxy HTTPS écoute sur 8443 et le service VLESS/Reality conserve le port 443.

Toute modification de Xray, x-ui, du pare-feu ou du shaping réseau doit être traitée séparément. Ce document ne prévoit aucune commande de tunnel ou de pair réseau.
