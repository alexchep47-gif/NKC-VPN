# NKC VPN Backend (prod)

**Protocol for the app: WireGuard only.** VLESS stays on the VPS unused until needed.

## Security rules
- Client **private key** is generated on the phone and **never** sent to the API, admin, or chat.
- Server stores only `publicKey` + assigns `10.0.0.x/32`.
- Admin auth supports the JWT from `POST /admin/login` and the VPS `X-NKC-Admin-Key` for plan activation.
- `deploy.sh` keeps the admin API key and JWT signing secret in root-only files and a mode-600 systemd environment file on the VPS; it prints the API key only when first generated. The systemd unit itself contains no secrets.
- Prefer SSH key login; disable password auth on sshd.

## Routes

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| GET | `/health` | — | health |
| POST | `/register` | — | `{token, publicKey}` from app |
| GET/POST | `/status` | — | plan + WireGuard config (no private key) |
| POST | `/referral/register` | — | sponsor link |
| POST | `/admin/login` | — | `{username,password}` → JWT |
| POST | `/admin/activate` | JWT or `X-NKC-Admin-Key` | assign IP + `wg set` + quota |

### `/status` WireGuard payload (example)
```json
{
  "ip": "10.0.0.4/32",
  "serverPublicKey": "wIBJsr8rugt+HLXB5S0vI6+RxScj7jPMkDSICnJMiXY=",
  "endpoint": "77.216.224.147:51820",
  "dns": "1.1.1.1,8.8.8.8",
  "mtu": 1280,
  "allowedIps": "0.0.0.0/0",
  "persistentKeepalive": 25,
  "protocol": "wireguard"
}
```
The app merges this with its **local** private key to build the tunnel.

## Env (systemd)
```
NKC_DATA_DIR=/root/nkc_api
NKC_WG_INTERFACE=wg0
NKC_WG_SERVER_PUBLIC_KEY=wIBJsr8rugt+HLXB5S0vI6+RxScj7jPMkDSICnJMiXY=
NKC_WG_ENDPOINT=77.216.224.147:51820
NKC_WG_DNS=1.1.1.1,8.8.8.8
NKC_WG_MTU=1280
NKC_ADMIN_USER=nkc-agent
NKC_ADMIN_PASSWORD=use-a-long-secret
NKC_JWT_SECRET=another-long-random
```

## Deploy
1. DuckDNS A record → VPS IP
2. SSH key auth (no password in chat)
3. Copy `api.py`, run venv + systemd (see `deploy.sh`)
4. `systemctl restart nkc-api`
5. `curl -s https://nkcvpn.duckdns.org/health`

## App sequence
1. First launch: generate WG keypair in secure storage → `POST /register`
2. User pays → admin `POST /admin/activate`
3. App `GET /status` → receives IP + server public key → `VpnService.connect()` WireGuard only
