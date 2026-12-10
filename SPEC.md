# NKC VPN — configuration

La pile réseau serveur utilisée par NKC VPN est VLESS/Reality via Xray et x-ui sur le port 443. L’API de forfaits et d’administration utilise HTTPS sur le port 8443.

Les paramètres de build Android sont injectés sans secret committé :

```text
NKC_SERVER_HOST=nkcvpn.duckdns.org
NKC_SERVER_PORT=443
NKC_PROTOCOL=vless-reality
NKC_API_BASE_URL=https://nkcvpn.duckdns.org:8443
NKC_API_KEY=<secret GitHub Actions>
```

Les tokens, forfaits, quotas, activations et révocations restent gérés par le backend NKC. Les secrets réels ne doivent jamais être ajoutés au dépôt.
