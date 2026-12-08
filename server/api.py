#!/usr/bin/env python3
"""
NKC VPN API — production
Protocol: WireGuard only (VLESS kept on VPS but unused by the app).

Rules:
- Client private key NEVER leaves the phone.
- Server only stores publicKey + assigns tunnel IP.
- Admin auth = JWT after /admin/login (not client tokens).

Listen: 127.0.0.1:8000 (Nginx TLS in front → https://nkcvpn.duckdns.org)
"""

from __future__ import annotations

import hashlib
import hmac
import os
import re
import secrets
import sqlite3
import subprocess
import time
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field, field_validator

# ── Config (env) ─────────────────────────────────────────────────────────────
DATA_DIR = Path(os.environ.get("NKC_DATA_DIR", "/root/nkc_api"))
DATA_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH = DATA_DIR / "nkc.db"

WG_INTERFACE = os.environ.get("NKC_WG_INTERFACE", "wg0")
WG_SERVER_PUBLIC_KEY = os.environ.get(
    "NKC_WG_SERVER_PUBLIC_KEY",
    "wIBJsr8rugt+HLXB5S0vI6+RxScj7jPMkDSICnJMiXY=",
).strip()
WG_ENDPOINT = os.environ.get("NKC_WG_ENDPOINT", "77.216.224.147:51820").strip()
WG_DNS = os.environ.get("NKC_WG_DNS", "1.1.1.1,8.8.8.8").strip()
WG_MTU = int(os.environ.get("NKC_WG_MTU", "1280"))
WG_SUBNET_PREFIX = os.environ.get("NKC_WG_SUBNET", "10.0.0")  # assigns .2 .. .254

JWT_SECRET = os.environ.get("NKC_JWT_SECRET", "").strip() or secrets.token_hex(32)
JWT_HOURS = int(os.environ.get("NKC_JWT_HOURS", "12"))
ADMIN_USER = os.environ.get("NKC_ADMIN_USER", "nkc-agent").strip()
ADMIN_PASS_HASH = os.environ.get("NKC_ADMIN_PASS_HASH", "").strip()
# Bootstrap: if no hash set, derive from NKC_ADMIN_PASSWORD once (set only at first boot)
ADMIN_PASSWORD_BOOTSTRAP = os.environ.get("NKC_ADMIN_PASSWORD", "").strip()

RATE_LIMIT_WINDOW = 60
RATE_LIMIT_MAX = 90

app = FastAPI(title="NKC VPN API", version="2.0.0", docs_url=None, redoc_url=None)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)

_rate: dict[str, list[float]] = {}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _hash_password(password: str, salt: Optional[str] = None) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), 120_000)
    return f"{salt}${digest.hex()}"


def _verify_password(password: str, stored: str) -> bool:
    try:
        salt, _ = stored.split("$", 1)
    except ValueError:
        return False
    return hmac.compare_digest(_hash_password(password, salt), stored)


def _b64url(data: bytes) -> str:
    import base64

    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _b64url_decode(data: str) -> bytes:
    import base64

    pad = "=" * (-len(data) % 4)
    return base64.urlsafe_b64decode(data + pad)


def issue_jwt(sub: str) -> str:
    import json

    header = _b64url(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    exp = int(time.time()) + JWT_HOURS * 3600
    payload = _b64url(json.dumps({"sub": sub, "role": "admin", "exp": exp}).encode())
    sig = _b64url(
        hmac.new(JWT_SECRET.encode(), f"{header}.{payload}".encode(), hashlib.sha256).digest()
    )
    return f"{header}.{payload}.{sig}"


def verify_jwt(token: str) -> dict[str, Any]:
    import json

    try:
        header_b64, payload_b64, sig_b64 = token.split(".")
    except ValueError as e:
        raise HTTPException(status_code=401, detail="Invalid token") from e
    expect = _b64url(
        hmac.new(
            JWT_SECRET.encode(), f"{header_b64}.{payload_b64}".encode(), hashlib.sha256
        ).digest()
    )
    if not hmac.compare_digest(expect, sig_b64):
        raise HTTPException(status_code=401, detail="Invalid signature")
    payload = json.loads(_b64url_decode(payload_b64))
    if int(payload.get("exp", 0)) < int(time.time()):
        raise HTTPException(status_code=401, detail="Token expired")
    if payload.get("role") != "admin":
        raise HTTPException(status_code=403, detail="Not admin")
    return payload


@contextmanager
def db():
    conn = sqlite3.connect(DB_PATH, timeout=15)
    conn.row_factory = sqlite3.Row
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_db() -> None:
    with db() as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS users (
              token TEXT PRIMARY KEY,
              public_key TEXT,
              ip TEXT UNIQUE,
              plan_name TEXT,
              quota_go REAL DEFAULT 0,
              consumed_go REAL DEFAULT 0,
              bandwidth_mbps REAL DEFAULT 10,
              active INTEGER DEFAULT 0,
              expires_at TEXT,
              activated_at TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT
            );
            CREATE TABLE IF NOT EXISTS recharges (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              token TEXT NOT NULL,
              plan_name TEXT,
              quota_go REAL,
              days INTEGER,
              bandwidth_mbps REAL,
              admin_user TEXT,
              created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS historique (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              token TEXT,
              action TEXT NOT NULL,
              detail TEXT,
              created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS admins (
              username TEXT PRIMARY KEY,
              password_hash TEXT NOT NULL,
              created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS referrals (
              invitee_token TEXT PRIMARY KEY,
              sponsor_token TEXT NOT NULL,
              created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS referral_counts (
              sponsor_token TEXT PRIMARY KEY,
              count INTEGER DEFAULT 0,
              bonus_claimed INTEGER DEFAULT 0
            );
            """
        )
        # Bootstrap admin
        row = conn.execute("SELECT username FROM admins WHERE username=?", (ADMIN_USER,)).fetchone()
        if not row:
            if ADMIN_PASS_HASH:
                ph = ADMIN_PASS_HASH
            elif ADMIN_PASSWORD_BOOTSTRAP:
                ph = _hash_password(ADMIN_PASSWORD_BOOTSTRAP)
            else:
                # temporary random password printed once in logs — set NKC_ADMIN_PASSWORD in systemd
                tmp = secrets.token_urlsafe(12)
                ph = _hash_password(tmp)
                print(f"[NKC] Bootstrap admin '{ADMIN_USER}' password: {tmp} (change via env)")
            conn.execute(
                "INSERT INTO admins(username, password_hash, created_at) VALUES (?,?,?)",
                (ADMIN_USER, ph, _utcnow().isoformat()),
            )


@app.on_event("startup")
def on_startup() -> None:
    init_db()


def client_ip(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else "0.0.0.0"


def rate_limit(request: Request) -> None:
    ip = client_ip(request)
    now = time.time()
    bucket = _rate.setdefault(ip, [])
    while bucket and now - bucket[0] > RATE_LIMIT_WINDOW:
        bucket.pop(0)
    if len(bucket) >= RATE_LIMIT_MAX:
        raise HTTPException(status_code=429, detail="Too many requests")
    bucket.append(now)


def require_admin_jwt(authorization: Optional[str] = Header(None)) -> dict[str, Any]:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing admin JWT")
    return verify_jwt(authorization[7:].strip())


def normalize_token(raw: str) -> str:
    t = (raw or "").strip().upper()
    if not t or len(t) > 128:
        raise HTTPException(status_code=400, detail="Invalid token")
    if not all(c.isalnum() or c in "-_" for c in t):
        raise HTTPException(status_code=400, detail="Invalid token charset")
    return t


_WG_PUBKEY_RE = re.compile(r"^[A-Za-z0-9+/]{42,44}={0,2}$")


def normalize_pubkey(raw: str) -> str:
    pk = (raw or "").strip()
    if not _WG_PUBKEY_RE.match(pk):
        raise HTTPException(status_code=400, detail="Invalid WireGuard public key")
    return pk


def log_hist(conn: sqlite3.Connection, token: Optional[str], action: str, detail: str) -> None:
    conn.execute(
        "INSERT INTO historique(token, action, detail, created_at) VALUES (?,?,?,?)",
        (token, action, detail[:800], _utcnow().isoformat()),
    )


def allocate_ip(conn: sqlite3.Connection) -> str:
    used = {
        r["ip"]
        for r in conn.execute("SELECT ip FROM users WHERE ip IS NOT NULL")
        if r["ip"]
    }
    for i in range(2, 255):
        candidate = f"{WG_SUBNET_PREFIX}.{i}"
        if candidate not in used:
            return candidate
    raise HTTPException(status_code=507, detail="No free tunnel IPs left")


def wg_set_peer(public_key: str, ip: str) -> None:
    """Add/update peer on live interface (no private keys involved)."""
    try:
        subprocess.run(
            ["wg", "set", WG_INTERFACE, "peer", public_key, "allowed-ips", f"{ip}/32"],
            check=True,
            capture_output=True,
            text=True,
            timeout=10,
        )
    except FileNotFoundError as e:
        raise HTTPException(status_code=500, detail="wg binary not found on server") from e
    except subprocess.CalledProcessError as e:
        raise HTTPException(status_code=500, detail=f"wg set failed: {e.stderr}") from e


def wg_remove_peer(public_key: str) -> None:
    if not public_key:
        return
    try:
        subprocess.run(
            ["wg", "set", WG_INTERFACE, "peer", public_key, "remove"],
            check=True,
            capture_output=True,
            text=True,
            timeout=10,
        )
    except Exception:
        # Best-effort: peer may already be gone
        pass


def wg_transfer_map() -> dict[str, tuple[int, int]]:
    """public_key -> (rx_bytes, tx_bytes) from `wg show transfer`."""
    out: dict[str, tuple[int, int]] = {}
    try:
        r = subprocess.run(
            ["wg", "show", WG_INTERFACE, "transfer"],
            check=True,
            capture_output=True,
            text=True,
            timeout=10,
        )
        for line in r.stdout.splitlines():
            parts = line.split()
            if len(parts) >= 3:
                out[parts[0]] = (int(parts[1]), int(parts[2]))
    except Exception:
        pass
    return out


def user_active(row: sqlite3.Row) -> bool:
    if not row or not row["active"]:
        return False
    if not row["expires_at"]:
        return False
    try:
        return datetime.fromisoformat(row["expires_at"]) > _utcnow()
    except ValueError:
        return False


def wireguard_client_config(ip: str) -> dict[str, Any]:
    """Returned to the app — NEVER includes private key."""
    return {
        "ip": f"{ip}/32",
        "serverPublicKey": WG_SERVER_PUBLIC_KEY,
        "endpoint": WG_ENDPOINT,
        "dns": WG_DNS,
        "mtu": WG_MTU,
        "allowedIps": "0.0.0.0/0",
        "persistentKeepalive": 25,
        "protocol": "wireguard",
    }


# ── Models ───────────────────────────────────────────────────────────────────
class RegisterBody(BaseModel):
    token: str = Field(..., min_length=4, max_length=128)
    publicKey: str = Field(..., min_length=40, max_length=64)


class StatusQuery(BaseModel):
    token: str = Field(..., min_length=4, max_length=128)


class AdminLoginBody(BaseModel):
    username: str
    password: str


class AdminActivateBody(BaseModel):
    token: str
    plan_name: str = Field(..., min_length=1, max_length=80)
    quota_go: float = Field(..., ge=0, le=99999)
    days: int = Field(..., ge=1, le=365)
    bandwidth_mbps: float = Field(default=10, ge=1, le=1000)


class AdminTokenBody(BaseModel):
    token: str


class ReferralBody(BaseModel):
    invitee_token: str
    sponsor_token: str


# ── Health ───────────────────────────────────────────────────────────────────
@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "nkc-vpn-api",
        "protocol": "wireguard",
        "ts": _utcnow().isoformat(),
    }


# ── Client routes ────────────────────────────────────────────────────────────
@app.post("/register")
def register(body: RegisterBody, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    """App sends token + publicKey generated on-device. Private key never sent."""
    token = normalize_token(body.token)
    pubkey = normalize_pubkey(body.publicKey)
    now = _utcnow().isoformat()
    with db() as conn:
        row = conn.execute("SELECT * FROM users WHERE token=?", (token,)).fetchone()
        if row:
            # Update public key if client reinstalled (old peer removed)
            old_pk = row["public_key"]
            if old_pk and old_pk != pubkey:
                wg_remove_peer(old_pk)
                # If was active, re-add with new key on same IP after activate
            conn.execute(
                "UPDATE users SET public_key=?, updated_at=? WHERE token=?",
                (pubkey, now, token),
            )
            log_hist(conn, token, "register_update", "public key updated")
            return {"ok": True, "registered": True, "updated": True}
        conn.execute(
            """INSERT INTO users(token, public_key, active, created_at, updated_at)
               VALUES (?,?,0,?,?)""",
            (token, pubkey, now, now),
        )
        log_hist(conn, token, "register", "new device")
    return {"ok": True, "registered": True, "updated": False}


@app.get("/status")
def status_get(token: str, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    return _status(normalize_token(token))


@app.post("/status")
def status_post(body: StatusQuery, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    return _status(normalize_token(body.token))


def _status(token: str) -> dict[str, Any]:
    with db() as conn:
        row = conn.execute("SELECT * FROM users WHERE token=?", (token,)).fetchone()
        if not row:
            return {
                "token": token,
                "active": False,
                "can_connect": False,
                "reason": "unknown_token",
                "wireguard": None,
                "plan": None,
            }
        active = user_active(row)
        # quota check
        if active and row["quota_go"] and float(row["quota_go"]) > 0:
            if float(row["consumed_go"] or 0) >= float(row["quota_go"]):
                active = False
        wg = None
        if active and row["ip"] and row["public_key"]:
            wg = wireguard_client_config(row["ip"])
        return {
            "token": token,
            "active": active,
            "can_connect": active and bool(row["ip"]) and bool(row["public_key"]),
            "reason": None if active else "inactive_or_expired",
            "wireguard": wg,
            "plan": {
                "name": row["plan_name"],
                "quota_go": row["quota_go"],
                "consumed_go": row["consumed_go"],
                "bandwidth_mbps": row["bandwidth_mbps"],
                "expires_at": row["expires_at"],
                "activated_at": row["activated_at"],
                "ip": row["ip"],
            }
            if row["plan_name"]
            else None,
        }


@app.post("/referral/register")
def referral_register(
    body: ReferralBody, request: Request, _: None = Depends(rate_limit)
) -> dict[str, Any]:
    invitee = normalize_token(body.invitee_token)
    sponsor = normalize_token(body.sponsor_token)
    if invitee == sponsor:
        raise HTTPException(status_code=400, detail="Cannot sponsor yourself")
    with db() as conn:
        existing = conn.execute(
            "SELECT sponsor_token FROM referrals WHERE invitee_token=?", (invitee,)
        ).fetchone()
        if existing:
            return {"ok": True, "already_registered": True}
        conn.execute(
            "INSERT INTO referrals(invitee_token, sponsor_token, created_at) VALUES (?,?,?)",
            (invitee, sponsor, _utcnow().isoformat()),
        )
        row = conn.execute(
            "SELECT count FROM referral_counts WHERE sponsor_token=?", (sponsor,)
        ).fetchone()
        if row:
            n = min(5, int(row["count"]) + 1)
            conn.execute(
                "UPDATE referral_counts SET count=? WHERE sponsor_token=?", (n, sponsor)
            )
        else:
            n = 1
            conn.execute(
                "INSERT INTO referral_counts(sponsor_token, count, bonus_claimed) VALUES (?,?,0)",
                (sponsor, n),
            )
        log_hist(conn, sponsor, "referral", f"from {invitee}")
        return {"ok": True, "sponsor_count": n}


# ── Admin auth ───────────────────────────────────────────────────────────────
@app.post("/admin/login")
def admin_login(body: AdminLoginBody, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    username = body.username.strip()
    with db() as conn:
        row = conn.execute(
            "SELECT password_hash FROM admins WHERE username=?", (username,)
        ).fetchone()
    if not row or not _verify_password(body.password, row["password_hash"]):
        raise HTTPException(status_code=401, detail="Invalid credentials")
    token = issue_jwt(username)
    return {"ok": True, "access_token": token, "token_type": "bearer", "expires_hours": JWT_HOURS}


@app.post("/admin/activate")
def admin_activate(
    body: AdminActivateBody,
    request: Request,
    admin: dict[str, Any] = Depends(require_admin_jwt),
) -> dict[str, Any]:
    token = normalize_token(body.token)
    now = _utcnow()
    exp = now + timedelta(days=body.days)
    with db() as conn:
        row = conn.execute("SELECT * FROM users WHERE token=?", (token,)).fetchone()
        if not row or not row["public_key"]:
            raise HTTPException(
                status_code=400,
                detail="User must open the app first (POST /register with publicKey)",
            )
        ip = row["ip"] or allocate_ip(conn)
        pubkey = row["public_key"]
        wg_set_peer(pubkey, ip)
        conn.execute(
            """UPDATE users SET
                 ip=?, plan_name=?, quota_go=?, consumed_go=0,
                 bandwidth_mbps=?, active=1,
                 activated_at=?, expires_at=?, updated_at=?
               WHERE token=?""",
            (
                ip,
                body.plan_name,
                body.quota_go,
                body.bandwidth_mbps,
                now.isoformat(),
                exp.isoformat(),
                now.isoformat(),
                token,
            ),
        )
        conn.execute(
            """INSERT INTO recharges(token, plan_name, quota_go, days, bandwidth_mbps, admin_user, created_at)
               VALUES (?,?,?,?,?,?,?)""",
            (
                token,
                body.plan_name,
                body.quota_go,
                body.days,
                body.bandwidth_mbps,
                admin.get("sub"),
                now.isoformat(),
            ),
        )
        log_hist(conn, token, "activate", f"{body.plan_name} {body.quota_go}Go {ip}")
    return {
        "ok": True,
        "token": token,
        "ip": ip,
        "plan_name": body.plan_name,
        "quota_go": body.quota_go,
        "expires_at": exp.isoformat(),
        "wireguard": wireguard_client_config(ip),
    }


@app.post("/admin/revoke")
def admin_revoke(
    body: AdminTokenBody,
    request: Request,
    admin: dict[str, Any] = Depends(require_admin_jwt),
) -> dict[str, Any]:
    token = normalize_token(body.token)
    with db() as conn:
        row = conn.execute("SELECT * FROM users WHERE token=?", (token,)).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="Unknown token")
        if row["public_key"]:
            wg_remove_peer(row["public_key"])
        conn.execute(
            "UPDATE users SET active=0, plan_name=NULL, updated_at=? WHERE token=?",
            (_utcnow().isoformat(), token),
        )
        log_hist(conn, token, "revoke", f"by {admin.get('sub')}")
    return {"ok": True, "token": token, "revoked": True}


@app.get("/admin/tokens")
def admin_tokens(admin: dict[str, Any] = Depends(require_admin_jwt)) -> dict[str, Any]:
    transfer = wg_transfer_map()
    users = []
    with db() as conn:
        for row in conn.execute("SELECT * FROM users ORDER BY created_at DESC"):
            rx, tx = transfer.get(row["public_key"] or "", (0, 0))
            users.append(
                {
                    "token": row["token"],
                    "ip": row["ip"],
                    "plan_name": row["plan_name"],
                    "quota_go": row["quota_go"],
                    "consumed_go": row["consumed_go"],
                    "bandwidth_mbps": row["bandwidth_mbps"],
                    "active": user_active(row),
                    "expires_at": row["expires_at"],
                    "transfer_rx": rx,
                    "transfer_tx": tx,
                    "has_pubkey": bool(row["public_key"]),
                }
            )
    return {"users": users, "count": len(users)}


@app.get("/admin/historique")
def admin_historique(
    token: str,
    admin: dict[str, Any] = Depends(require_admin_jwt),
) -> dict[str, Any]:
    t = normalize_token(token)
    with db() as conn:
        hist = [
            dict(r)
            for r in conn.execute(
                "SELECT action, detail, created_at FROM historique WHERE token=? ORDER BY id DESC LIMIT 100",
                (t,),
            )
        ]
        recharges = [
            dict(r)
            for r in conn.execute(
                "SELECT plan_name, quota_go, days, bandwidth_mbps, admin_user, created_at FROM recharges WHERE token=? ORDER BY id DESC",
                (t,),
            )
        ]
    return {"token": t, "historique": hist, "recharges": recharges}


@app.get("/admin/stats")
def admin_stats(admin: dict[str, Any] = Depends(require_admin_jwt)) -> dict[str, Any]:
    transfer = wg_transfer_map()
    total_rx = sum(v[0] for v in transfer.values())
    total_tx = sum(v[1] for v in transfer.values())
    with db() as conn:
        total = conn.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"]
        active = 0
        for row in conn.execute("SELECT * FROM users"):
            if user_active(row):
                active += 1
    return {
        "users": total,
        "active": active,
        "wg_peers_transfer": len(transfer),
        "transfer_rx_bytes": total_rx,
        "transfer_tx_bytes": total_tx,
    }


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("api:app", host="127.0.0.1", port=8000, workers=2)
