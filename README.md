# NKC VPN

Client Android **NKC VPN** — connexion, forfaits, partage et parrainage.

**Site :** [https://alexchep47-gif.github.io/NKC-VPN/](https://alexchep47-gif.github.io/NKC-VPN/)  
**Dernière APK :** [Releases / Latest](https://github.com/alexchep47-gif/NKC-VPN/releases/latest)

Slogan : *Un VPN rapide, stable et simple.*

## Télécharger

1. Ouvre [la dernière release](https://github.com/alexchep47-gif/NKC-VPN/releases/latest).
2. Télécharge `NKC-VPN-vX.Y.Z.apk`.
3. Autorise les sources inconnues, puis installe.

Android 9+ · APK < 70 Mo.

## Fonctionnalités

- Accueil = **Connecter** (1 action principale)
- Forfaits officiels (BEST SELLER 5 Go / 3 jours / 500 F mis en avant)
- Paramètres : token, partage, mode sombre, langue, support
- Parrainage : saisie du code du parrain, compteur validé 5/5 puis bouton « Obtenir »
- Notifications (connexion, quota 50 %, expiration, mises à jour)
- Le service VPN foreground reste actif quand l’application passe en arrière-plan ou change d’onglet

## Développement

```bash
flutter pub get
dart run tool/generate_config.dart
flutter analyze
flutter test
flutter build apk --release
```

Secrets et placeholders : voir `.env.example`. Ne jamais committer `.env`.
La CI et l’application utilisent `NKC_API_BASE_URL` (pas `API_BASE_URL`). L’API est actuellement configurée sur `http://77.216.224.147:8000`; Android n’autorise le HTTP en clair que vers cette IP. HTTP ne chiffre ni le mot de passe administrateur ni les jetons : utiliser une terminaison HTTPS avant tout usage sur un réseau non fiable.

## GitHub Pages

La page publique est dans `docs/` et se déploie via `.github/workflows/pages.yml`.

Si le site n’apparaît pas encore :

1. **Settings → Pages**
2. Source : **GitHub Actions**
3. Relance le workflow **Deploy GitHub Pages**

Lien attendu : `https://alexchep47-gif.github.io/NKC-VPN/`
