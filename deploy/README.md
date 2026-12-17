# Mise en service de NKC VPN 3.1.0

L'ordre compte : le serveur d'abord, l'application ensuite.

1. **Serveur.** Sur le VPS, en root :
   ```bash
   curl -fsSLO https://raw.githubusercontent.com/alexchep47-gif/NKC-VPN/main/deploy/update_nkc_api.sh
   bash update_nkc_api.sh --check   # diagnostic, ne change rien
   bash update_nkc_api.sh           # met à jour, revient en arrière si ça échoue
   ```
   Première installation : `deploy/install_nkc_api.sh`.
2. **Application.** Publier l'étiquette `v3.1.0` : GitHub Actions construit, signe et publie l'APK.
3. **Essai réel.** Activer un forfait test, se connecter, ouvrir un site, vérifier que le quota baisse.

## Réglages utiles (`/etc/nkc-vpn/nkc-api.env`)

| Variable | Valeur avec 3x-ui |
| :--- | :--- |
| `NKC_XRAY_EXECUTABLE` | `/usr/local/x-ui/bin/xray-linux-amd64` |
| `NKC_XRAY_API_ADDRESS` | `127.0.0.1:62789` |
| `NKC_XRAY_INBOUND_TAG` | étiquette de l'inbound 443, par exemple `in-443-tcp` |
| `NKC_REQUIRE_SHAPING` | `1` pour refuser la connexion si le plafond de débit ne peut pas être appliqué |

Les comptes ajoutés par l'API n'apparaissent pas dans le panneau 3x-ui : c'est normal.
Xray les oublie à chaque redémarrage, l'API les remet automatiquement.
