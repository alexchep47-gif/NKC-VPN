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
   | `NKC_ADMIN_USER` | identifiant administrateur de l'API |
   | `NKC_ADMIN_PASSWORD` | mot de passe administrateur, 12 caractères minimum |
   | `VPS_HOST_KEY` *(facultatif)* | ligne `known_hosts` du VPS, pour épingler sa clé |
   | `CERTBOT_EMAIL` *(facultatif)* | adresse pour les alertes Let's Encrypt |

4. **Actions → Deploy backend → Run workflow** :
   - `inspect` d'abord : décrit le serveur, ne change rien.
   - `deploy` ensuite : installe ou met à jour. Relançable sans risque.

## Ce que `deploy` fait sur le VPS

- Ajoute à 3x-ui un inbound VLESS/Reality `nkc-reality` (port 8443 par défaut) s'il n'existe pas.
  Les autres inbounds ne changent pas ; la base x-ui est sauvegardée et remise si 3x-ui ne redémarre pas.
  Reality imite `nkc-vpn.online`, servi par le nginx du VPS.
- Installe l'API dans `/opt/nkc-vpn`, service `nkc-api` sur `127.0.0.1:8010`.
  Ce qui tourne déjà sur le port 8000 n'est pas touché.
- Ajoute à nginx le site séparé `api.nkc-vpn.online` (certificat Let's Encrypt) ;
  `nginx -t` est vérifié à chaque étape et l'ancienne configuration remise en cas d'échec.
  La racine `https://nkc-vpn.online` n'est pas modifiée.
- Vérifie que l'API ajoute et retire un vrai compte dans Xray, puis répond en HTTPS depuis Internet.

Sauvegardes : `/var/backups/nkc-vpn/<date>`.

Les comptes ajoutés par l'API n'apparaissent pas dans le panneau 3x-ui : c'est normal.
Xray les oublie à chaque redémarrage de 3x-ui, l'API les remet automatiquement en moins d'une minute.

## Application

Publier l'étiquette `v3.1.0` : GitHub Actions construit, signe et publie l'APK.
Essai réel : activer un forfait test, se connecter, ouvrir un site, vérifier que le quota baisse.
