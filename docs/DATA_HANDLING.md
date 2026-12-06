# NKC VPN — Données et sécurité v1

## Décision actuelle

Tant que la politique définitive et le contrat backend ne sont pas fournis, NKC VPN utilise uniquement un stockage de session en mémoire. Aucune donnée de session n’est écrite sur le disque.

## Données conservées temporairement en mémoire

- Le token et les métadonnées du forfait actif, uniquement pendant la session de l’application.
- Le quota total et restant retourné par le service autorisé.
- La date d’expiration retournée par le service autorisé.
- L’état de connexion courant.

La session est effacée explicitement lors de la déconnexion ou de l’effacement de session. Une persistance Android pourra être ajoutée uniquement après décision claire sur la durée de conservation, la révocation et la protection cryptographique.

## Données non stockées

NKC VPN ne stocke pas par défaut :

- mot de passe ;
- numéro de carte bancaire ou données de paiement ;
- contenu du trafic VPN ;
- historique de navigation ;
- liste des sites visités ;
- clé API dans les logs ;
- token dans les logs ;
- données personnelles non nécessaires à l’activation ou au support.

## Règles de logs

Les clés API, tokens et en-têtes `Authorization: Bearer ...` doivent être masqués avant tout log. Les réponses serveur ne doivent pas être écrites intégralement dans les logs en production.

## Autorité métier

Le serveur décide de l’activation, du quota, de l’expiration et de la révocation. L’application ne doit pas fabriquer une autorisation locale à partir d’une valeur saisie par l’utilisateur.

## À confirmer avant publication

- durée exacte de conservation ;
- procédure d’effacement d’un appareil ;
- besoin éventuel de reconnexion après redémarrage ;
- données réellement collectées par le backend ;
- politique de confidentialité publique et juridiction applicable.
