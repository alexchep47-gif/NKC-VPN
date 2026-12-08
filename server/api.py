#!/usr/bin/env python3
"""
NKC VPN API — FastAPI on 127.0.0.1:8000
Nginx terminates TLS on nkcvpn.duckdns.org and proxies here.

Deploy:
  pip install fastapi uvicorn[standard] pydantic
  export NKC_ADMIN_API_KEY='change-me-long-random'
  uvicorn api:app --host 127.0.0.1 --port 8000
"""

from __future__ import annotations

import hashlib
import os
import sqlite3
import time
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field, field_validator

# ── Paths & secrets ──────────────────────────────────────────────────────────
DATA_DIR = Path(os.environ.get("NKC_DATA_DIR", "/root/nkc_api"))
DATA_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH = DATA_DIR / "nkc.db"
ADMIN_API_KEY = os.environ.get("NKC_ADMIN_API_KEY", "").strip()
RATE_LIMIT_WINDOW = 60  # seconds
RATE_LIMIT_MAX = 60  # requests per IP per window

app = FastAPI(title="NKC VPN API", version="1.0.0", docs_url=None, redoc_url=None)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)

# In-memory rate buckets (IP -> list of timestamps)
_rate: dict[str, list[float]] = {}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _hash_ip(ip: str) -> str:
    return hashlib.sha256(ip.encode()).hexdigest()[:16]


@contextmanager
def db():
    conn = sqlite3.connect(DB_PATH, timeout=10)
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
            CREATE TABLE IF NOT EXISTS tokens (
              token TEXT PRIMARY KEY,
              plan_name TEXT,
              plan_gb REAL,
              plan_days INTEGER,
              bandwidth_mbps REAL,
              activated_at TEXT,
              expires_at TEXT,
              revoked INTEGER DEFAULT 0,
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
            CREATE TABLE IF NOT EXISTS audit (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              action TEXT NOT NULL,
              detail TEXT,
              ip_hash TEXT,
              created_at TEXT NOT NULL
            );
            """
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
    # drop old
    while bucket and now - bucket[0] > RATE_LIMIT_WINDOW:
        bucket.pop(0)
    if len(bucket) >= RATE_LIMIT_MAX:
        raise HTTPException(status_code=429, detail="Too many requests")
    bucket.append(now)


def require_admin(authorization: Optional[str] = Header(None)) -> None:
    if not ADMIN_API_KEY:
        raise HTTPException(status_code=503, detail="Admin key not configured on server")
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing admin token")
    token = authorization[7:].strip()
    if token != ADMIN_API_KEY:
        raise HTTPException(status_code=403, detail="Invalid admin token")


def normalize_token(raw: str) -> str:
    t = (raw or "").strip().upper()
    if not t or len(t) > 128:
        raise HTTPException(status_code=400, detail="Invalid token")
    # allow alnum + - _
    if not all(c.isalnum() or c in "-_" for c in t):
        raise HTTPException(status_code=400, detail="Invalid token charset")
    return t


def audit(conn: sqlite3.Connection, action: str, detail: str, ip: str) -> None:
    conn.execute(
        "INSERT INTO audit(action, detail, ip_hash, created_at) VALUES (?,?,?,?)",
        (action, detail[:500], _hash_ip(ip), _utcnow().isoformat()),
    )


# ── Models ───────────────────────────────────────────────────────────────────
class TokenBody(BaseModel):
    token: str = Field(..., min_length=4, max_length=128)

    @field_validator("token")
    @classmethod
    def up(cls, v: str) -> str:
        return v.strip().upper()


class ReferralBody(BaseModel):
    invitee_token: str = Field(..., min_length=4, max_length=128)
    sponsor_token: str = Field(..., min_length=4, max_length=128)

    @field_validator("invitee_token", "sponsor_token")
    @classmethod
    def up(cls, v: str) -> str:
        return v.strip().upper()


class AdminActivateBody(BaseModel):
    token: str = Field(..., min_length=4, max_length=128)
    plan_name: str = Field(..., min_length=1, max_length=80)
    plan_gb: float = Field(..., ge=0, le=99999)
    plan_days: int = Field(..., ge=1, le=365)
    bandwidth_mbps: Optional[float] = Field(default=10, ge=1, le=1000)

    @field_validator("token")
    @classmethod
    def up(cls, v: str) -> str:
        return v.strip().upper()


class AdminRevokeBody(BaseModel):
    token: str = Field(..., min_length=4, max_length=128)

    @field_validator("token")
    @classmethod
    def up(cls, v: str) -> str:
        return v.strip().upper()


# ── Public routes ────────────────────────────────────────────────────────────
@app.get("/health")
def health() -> dict[str, Any]:
    return {"ok": True, "service": "nkc-vpn-api", "ts": _utcnow().isoformat()}


@app.post("/v1/status")
def status(body: TokenBody, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    token = normalize_token(body.token)
    with db() as conn:
        row = conn.execute("SELECT * FROM tokens WHERE token=?", (token,)).fetchone()
        if not row:
            return {"token": token, "active": False, "revoked": False, "plan": None}
        revoked = bool(row["revoked"])
        exp = row["expires_at"]
        active = False
        if not revoked and exp:
            try:
                active = datetime.fromisoformat(exp) > _utcnow()
            except ValueError:
                active = False
        return {
            "token": token,
            "active": active,
            "revoked": revoked,
            "plan": {
                "name": row["plan_name"],
                "gb": row["plan_gb"],
                "days": row["plan_days"],
                "bandwidth_mbps": row["bandwidth_mbps"],
                "activated_at": row["activated_at"],
                "expires_at": row["expires_at"],
            }
            if row["plan_name"]
            else None,
        }


@app.post("/v1/activate")
def activate_poll(body: TokenBody, request: Request, _: None = Depends(rate_limit)) -> dict[str, Any]:
    """Client polls after admin activation."""
    return status(body, request, None)


@app.post("/v1/referral/register")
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
            return {
                "ok": True,
                "already_registered": True,
                "sponsor_token": existing["sponsor_token"],
            }

        now = _utcnow().isoformat()
        conn.execute(
            "INSERT INTO referrals(invitee_token, sponsor_token, created_at) VALUES (?,?,?)",
            (invitee, sponsor, now),
        )
        row = conn.execute(
            "SELECT count FROM referral_counts WHERE sponsor_token=?", (sponsor,)
        ).fetchone()
        if row:
            new_count = min(5, int(row["count"]) + 1)
            conn.execute(
                "UPDATE referral_counts SET count=? WHERE sponsor_token=?",
                (new_count, sponsor),
            )
        else:
            new_count = 1
            conn.execute(
                "INSERT INTO referral_counts(sponsor_token, count, bonus_claimed) VALUES (?,?,0)",
                (sponsor, new_count),
            )
        audit(conn, "referral_register", f"{invitee}->{sponsor}", client_ip(request))
        return {"ok": True, "already_registered": False, "sponsor_count": new_count}


@app.post("/v1/referral/status")
def referral_status(
    body: TokenBody, request: Request, _: None = Depends(rate_limit)
) -> dict[str, Any]:
    token = normalize_token(body.token)
    with db() as conn:
        row = conn.execute(
            "SELECT count, bonus_claimed FROM referral_counts WHERE sponsor_token=?",
            (token,),
        ).fetchone()
        count = int(row["count"]) if row else 0
        claimed = bool(row["bonus_claimed"]) if row else False
        return {
            "token": token,
            "count": count,
            "bonus_ready": count >= 5 and not claimed,
            "bonus_claimed": claimed,
        }


@app.post("/v1/referral/claim")
def referral_claim(
    body: TokenBody, request: Request, _: None = Depends(rate_limit)
) -> dict[str, Any]:
    token = normalize_token(body.token)
    with db() as conn:
        row = conn.execute(
            "SELECT count, bonus_claimed FROM referral_counts WHERE sponsor_token=?",
            (token,),
        ).fetchone()
        if not row or int(row["count"]) < 5:
            raise HTTPException(status_code=400, detail="Bonus not ready")
        if row["bonus_claimed"]:
            return {"ok": True, "already_claimed": True, "gb": 1}

        # Grant 1 GB / 1 day bonus plan (merge with existing if active)
        now = _utcnow()
        exp = now + timedelta(days=1)
        existing = conn.execute("SELECT * FROM tokens WHERE token=?", (token,)).fetchone()
        if existing and not existing["revoked"] and existing["expires_at"]:
            try:
                cur_exp = datetime.fromisoformat(existing["expires_at"])
                if cur_exp > now:
                    # add 1 GB on top of remaining-like field: bump plan_gb
                    new_gb = float(existing["plan_gb"] or 0) + 1.0
                    conn.execute(
                        "UPDATE tokens SET plan_gb=?, plan_name=? WHERE token=?",
                        (new_gb, (existing["plan_name"] or "PLAN") + " +1Go", token),
                    )
                else:
                    conn.execute(
                        """UPDATE tokens SET plan_name=?, plan_gb=?, plan_days=?, 
                           activated_at=?, expires_at=?, revoked=0 WHERE token=?""",
                        ("BONUS PARRAINAGE 1 Go", 1.0, 1, now.isoformat(), exp.isoformat(), token),
                    )
            except ValueError:
                conn.execute(
                    """INSERT OR REPLACE INTO tokens
                       (token, plan_name, plan_gb, plan_days, bandwidth_mbps, activated_at, expires_at, revoked, created_at)
                       VALUES (?,?,?,?,?,?,?,0,?)""",
                    (token, "BONUS PARRAINAGE 1 Go", 1.0, 1, 10.0, now.isoformat(), exp.isoformat(), now.isoformat()),
                )
        else:
            conn.execute(
                """INSERT OR REPLACE INTO tokens
                   (token, plan_name, plan_gb, plan_days, bandwidth_mbps, activated_at, expires_at, revoked, created_at)
                   VALUES (?,?,?,?,?,?,?,0,?)""",
                (token, "BONUS PARRAINAGE 1 Go", 1.0, 1, 10.0, now.isoformat(), exp.isoformat(), now.isoformat()),
            )

        conn.execute(
            "UPDATE referral_counts SET bonus_claimed=1 WHERE sponsor_token=?", (token,)
        )
        audit(conn, "referral_claim", token, client_ip(request))
        return {"ok": True, "already_claimed": False, "gb": 1, "plan_name": "BONUS PARRAINAGE 1 Go"}


# ── Admin routes ─────────────────────────────────────────────────────────────
@app.post("/v1/admin/activate")
def admin_activate(
    body: AdminActivateBody,
    request: Request,
    _: None = Depends(require_admin),
) -> dict[str, Any]:
    token = normalize_token(body.token)
    now = _utcnow()
    exp = now + timedelta(days=body.plan_days)
    with db() as conn:
        existing = conn.execute("SELECT created_at FROM tokens WHERE token=?", (token,)).fetchone()
        created = existing["created_at"] if existing else now.isoformat()
        conn.execute(
            """INSERT OR REPLACE INTO tokens
               (token, plan_name, plan_gb, plan_days, bandwidth_mbps, activated_at, expires_at, revoked, created_at)
               VALUES (?,?,?,?,?,?,?,0,?)""",
            (
                token,
                body.plan_name,
                body.plan_gb,
                body.plan_days,
                body.bandwidth_mbps,
                now.isoformat(),
                exp.isoformat(),
                created,
            ),
        )
        audit(conn, "admin_activate", f"{token} {body.plan_name}", client_ip(request))
    return {
        "ok": True,
        "token": token,
        "plan_name": body.plan_name,
        "plan_gb": body.plan_gb,
        "expires_at": exp.isoformat(),
    }


@app.post("/v1/admin/revoke")
def admin_revoke(
    body: AdminRevokeBody,
    request: Request,
    _: None = Depends(require_admin),
) -> dict[str, Any]:
    token = normalize_token(body.token)
    with db() as conn:
        conn.execute("UPDATE tokens SET revoked=1, plan_name=NULL WHERE token=?", (token,))
        audit(conn, "admin_revoke", token, client_ip(request))
    return {"ok": True, "token": token, "revoked": True}


@app.get("/v1/admin/stats")
def admin_stats(_: None = Depends(require_admin)) -> dict[str, Any]:
    with db() as conn:
        total = conn.execute("SELECT COUNT(*) AS c FROM tokens").fetchone()["c"]
        revoked = conn.execute("SELECT COUNT(*) AS c FROM tokens WHERE revoked=1").fetchone()["c"]
        active = 0
        now = _utcnow()
        for row in conn.execute("SELECT expires_at, revoked FROM tokens"):
            if row["revoked"]:
                continue
            if row["expires_at"]:
                try:
                    if datetime.fromisoformat(row["expires_at"]) > now:
                        active += 1
                except ValueError:
                    pass
        return {"tokens": total, "active": active, "revoked": revoked}


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("api:app", host="127.0.0.1", port=8000, reload=False)
