# Mise en service de NKC VPN

L'ordre compte : le serveur d'abord, l'application ensuite.

## Serveur : par GitHub Actions, depuis un téléphone

1. **DNS** : un enregistrement A `api` → l'IP du VPS, en « DNS only » si le domaine passe par Cloudflare.
2. **Clé SSH dédiée** : créée pour ce déploiement seulement. La clé publique va dans
   `/root/.ssh/authorized_keys` du VPS, la clé privée dans le secret `VPS_SSH_KEY`.
3. **Secrets du dépôt** (Settings → Secrets and variables → Actions) :

   | Secret | Contenu |
   | :--- | :--- |
   | `VPS_HOST` | IP du VPS |
   | `VPS_USER` | `root` |
   | `VPS_SSH_KEY` | clé privée dédiée (texte complet, lignes BEGIN/END comprises) |
   | `NKC_ADMIN_USER` | identifiant administrateur, première installation seulement (une mise à jour garde celui du serveur) |
   | `NKC_ADMIN_PASSWORD` | mot de passe administrateur, 12 caractères minimum, première installation seulement |
   | `VPS_HOST_KEY` *(facultatif)* | ligne `known_hosts` du VPS, pour épingler sa clé |
   | `CERTBOT_EMAIL` *(facultatif)* | adresse pour les alertes Let's Encrypt |

4. **Actions → Deploy backend → Run workflow** :
   - `inspect` d'abord : décrit le serveur, ne change rien.
   - `deploy` ensuite : installe ou met à jour. Relançable sans risque.

## Ce que `deploy` fait sur le VPS

- Ajoute à 3x-ui un inbound VLESS/Reality `nkc-reality` (port 8444 par défaut ; 8443 est pris par nginx) s'il n'existe pas.
  Les autres inbounds ne changent pas ; la base x-ui est sauvegardée et remise si 3x-ui ne redémarre pas.
  Le redémarrage de 3x-ui coupe les autres inbounds quelques secondes.
  Reality imite `nkc-vpn.online`, servi par le nginx du VPS.
  `reality_replace_tag` (vide par défaut) remplace un inbound qui occupe ce port, seulement s'il n'a aucun compte.
- Accès WebSocket + TLS pour les réseaux qui ne laissent passer que le web (`nkcvpn.nkc-vpn.online`) :
  - inbound `nkc-ws` sur `127.0.0.1:10085`, chemin secret gardé dans `NKC_WS_PATH` ;
  - port 443 (MTN) : une location WebSocket ajoutée au site nginx `nkcvpn` (`/etc/nginx/snippets/nkc-ws.conf`) ;
  - port 80 (Orange) : un bloc `stream` (`/etc/nginx/nkc-stream.conf`) lit le début de chaque connexion
    sans la déchiffrer ; TLS va au nginx du port 443, HTTP simple aux sites dont le `listen 80` passe sur 8080.
    Les certificats Let's Encrypt se renouvellent alors par 8080 (`http01_port = 8080`), vérifié par
    `certbot renew --dry-run` ; les réponses HTTP du port 80 doivent rester identiques.
  - nginx est rechargé, jamais arrêté. Une étape qui échoue est annulée (fichiers remis, rechargement)
    et la voie correspondante n'est pas proposée aux téléphones ; le déploiement se termine alors en « PARTIEL ».
- Si le service `nkc-api` existe déjà (cas du VPS actuel, port 8000), il est mis à jour sur place :
  même port, même unité systemd, même base de comptes, même compte administrateur, même secret JWT.
  Seuls le code et les réglages Xray/Reality du fichier `/etc/nkc-vpn/nkc-api.env` changent ;
  ses autres lignes sont gardées. Sinon l'API est installée sur `127.0.0.1:8010`.
- nginx : si `api.nkc-vpn.online` est déjà servi en HTTPS vers le port de l'API (cas du VPS actuel),
  nginx n'est pas touché. Sinon un site séparé est ajouté (certificat Let's Encrypt),
  avec `nginx -t` à chaque étape et retour à l'ancienne configuration en cas d'échec.
  La racine `https://nkc-vpn.online` n'est jamais modifiée.
- Vérifie que l'API ajoute et retire un vrai compte dans Xray avant de remplacer quoi que ce soit,
  puis qu'elle répond en HTTPS depuis Internet.
- Fait une vraie connexion VPN depuis Internet (action `test`, aussi lançable seule) :
  compte temporaire, VLESS/Reality puis chaque voie WebSocket + TLS (ports 80 et 443) jusqu'au VPS,
  page chargée, IP de sortie = celle du VPS, compte retiré.

Sauvegardes : `/var/backups/nkc-vpn/<date>`.

Les comptes ajoutés par l'API n'apparaissent pas dans le panneau 3x-ui : c'est normal.
Xray les oublie à chaque redémarrage de 3x-ui, l'API les remet automatiquement en moins d'une minute.

## Application

Réglages > Connexion > Voie d'accès : Automatique (par défaut : essaie Standard, Orange et MTN,
la dernière qui a marché en premier), Standard (Reality), Orange (port 80) ou MTN (port 443).
Même compte et même forfait sur toutes les voies.

Publier l'étiquette `v3.1.0` : GitHub Actions construit, signe et publie l'APK.
Essai réel : activer un forfait test, se connecter, ouvrir un site, vérifier que le quota baisse.
