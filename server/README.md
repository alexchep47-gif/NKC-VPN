# NKC VPN Backend

## Stack
- **FastAPI** on `127.0.0.1:8000`
- **Nginx** reverse proxy + **Let's Encrypt** on `nkcvpn.duckdns.org`
- **SQLite** under `/root/nkc_api/nkc.db`
- Rate-limit: 60 req / IP / minute
- Admin routes require `Authorization: Bearer <NKC_ADMIN_API_KEY>`

## Endpoints
| Method | Path | Auth | Role |
|--------|------|------|------|
| GET | `/health` | no | healthcheck |
| POST | `/v1/status` | no | token status |
| POST | `/v1/activate` | no | client poll after admin activation |
| POST | `/v1/referral/register` | no | filleul → parrain |
| POST | `/v1/referral/status` | no | compteur parrain |
| POST | `/v1/referral/claim` | no | bonus 1 Go |
| POST | `/v1/admin/activate` | admin | activate plan |
| POST | `/v1/admin/revoke` | admin | revoke |
| GET | `/v1/admin/stats` | admin | counts |

## Deploy (on VPS as root)
1. Point DuckDNS `nkcvpn` A record → `77.216.224.147`
2. Copy `api.py` + `deploy.sh` to the server
3. `chmod +x deploy.sh && ./deploy.sh`
4. Save the generated `NKC_ADMIN_API_KEY`
5. Put the same URL in the Flutter app: `https://nkcvpn.duckdns.org`

## Security checklist
- Change root password if it was ever shared in chat
- Never commit WireGuard private keys or API keys to GitHub
- Prefer TLS/Reality for V2Ray on 443 (currently TLS off is weak)
- Keep WireGuard UDP 51820 open only if needed
- Rotate `NKC_ADMIN_API_KEY` periodically
