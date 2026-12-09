# NKC VPN

Client Android **NKC VPN** — Xray VLESS + REALITY, forfaits administrés côté serveur.

**Site :** [https://alexchep47-gif.github.io/NKC-VPN/](https://alexchep47-gif.github.io/NKC-VPN/)

**Dernière APK :** [Releases / Latest](https://github.com/alexchep47-gif/NKC-VPN/releases/latest)

**API configurée :** `https://nkcvpn.duckdns.org:2053/panel/`

Slogan : *Un VPN rapide, stable et simple.*

## Télécharger

1. Ouvre [la dernière release](https://github.com/alexchep47-gif/NKC-VPN/releases/latest).
2. Télécharge `NKC-VPN-vX.Y.Z.apk`.
3. Autorise les sources inconnues, puis installe.

Android 9+ · APK < 70 Mo.

## Fonctionnalités

- Tunnel Android Xray via `VpnService` et libXray; connexion sur le réseau data ou Wi‑Fi déjà disponible
- Session client liée à un appareil; forfaits et quotas décidés par le serveur
- Deux comptes administrateur distincts avec les mêmes droits de gestion
- Activation, révocation, renouvellement, réinitialisation d’appareil, statistiques et fréquence de comptage administrables
- Accueil = **Connecter** (1 action principale)
- Forfaits officiels (BEST SELLER 5 Go / 3 jours / 500 F mis en avant)
- Paramètres : token, partage, mode sombre, langue, support
- Parrainage serveur : code unique, application, validation au premier accès VPN et historique
- Notifications (connexion, quota 50 %, expiration, mises à jour)

## Développement

```bash
flutter pub get
dart run tool/prepare_assets.dart
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
python3 -m unittest discover -s server -p 'test_*.py'
```

`.env.example` décrit uniquement les variables privées du backend VPS. Ne jamais committer `.env`, les identifiants admin en clair, les secrets JWT ou l’AAR libXray. La CI télécharge l’AAR officiel et contrôle son SHA-256 avant de compiler l’APK.

Les routes de l’application sont celles du backend NKC VPN (`/v1/*` et `/api/referral/*`). L’URL `/panel/` désigne le chemin public configuré par le VPS ; l’interface d’administration x-ui ne remplace pas le backend métier NKC VPN.

Le workflow GitHub Actions valide et dépose un artefact candidat. Le tunnel n’est considéré comme validé qu’après un build Android vert et un essai réel sur appareil. Le partage hotspot complet dépend aussi du forwarding/NAT Android ; les routes VPN ne suffisent pas à elles seules à faire entrer le trafic des clients tethering dans un `VpnService`.

## GitHub Pages

La page publique est dans `docs/` et se déploie via `.github/workflows/pages.yml`.

Si le site n’apparaît pas encore :

1. **Settings → Pages**
2. Source : **GitHub Actions**
3. Relance le workflow **Deploy GitHub Pages**

Lien attendu : `https://alexchep47-gif.github.io/NKC-VPN/`
