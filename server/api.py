"""Backend autoritaire NKC VPN pour Xray.

Les tokens sont hachés dans SQLite. Aucun secret API commun n'est envoyé dans
l'application mobile. L'API Xray et le gestionnaire de trafic restent locaux.
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import hmac
import ipaddress
import json
import logging
import mimetypes
import os
import re
import secrets
import sqlite3
import threading
import time
import uuid
from contextlib import asynccontextmanager
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from fastapi import FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field

from .traffic_shaper import MAX_MARK

TOKEN_PATTERN = re.compile(r"^NKC(?:-[A-Z0-9]{4}){6}$")
BANDWIDTH_CHOICES = {1, 2, 5, 10, 20, 50, 100}
BYTES_PER_GB = 1_000_000_000
UNLIMITED_GB = 9999.0
# What happens when a plan's data is used up: cut the account off, or keep it
# connected at THROTTLE_MBPS until the admin renews the plan.
QUOTA_POLICIES = ("suspend", "throttle")
THROTTLE_MBPS = 1.0
SERVED_STATUSES = frozenset({"active", "throttled"})
LOGIN_MAX_FAILURES = 5
LOGIN_WINDOW_SECONDS = 15 * 60
# Large on purpose: mobile operators put many customers behind one address.
SESSION_MAX_PER_MINUTE = 240
STATUS_MAX_PER_MINUTE = 120
mimetypes.add_type("application/manifest+json", ".webmanifest")
_HERE = Path(__file__).resolve().parent
# The web app (PWA) and the price grid ship with the API: same origin, no CORS.
PWA_DIRECTORY = _HERE / "pwa"
PRICE_FILES = (_HERE / "prices.json", _HERE.parent / "assets" / "prices.json")
PWA_HEADERS = {
    "Content-Security-Policy": (
        "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; "
        "connect-src 'self' https://api.github.com; manifest-src 'self'; worker-src 'self'; "
        "frame-ancestors 'none'; base-uri 'self'; form-action 'self'"
    ),
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
}

_LOG = logging.getLogger(__name__)
# Xray commands of one account must not interleave between a request and the worker.
_PROVISION_LOCK = threading.Lock()

_REFERRALS_TABLE = """
            CREATE TABLE IF NOT EXISTS referrals (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                referrer_id INTEGER NOT NULL,
                referred_id INTEGER NOT NULL UNIQUE,
                code TEXT NOT NULL,
                device_id TEXT NOT NULL,
                ip_address TEXT,
                status TEXT NOT NULL DEFAULT 'pending',
                created_at TEXT NOT NULL,
                validated_at TEXT,
                rewarded_at TEXT,
                FOREIGN KEY(referrer_id) REFERENCES tokens(id) ON DELETE CASCADE,
                FOREIGN KEY(referred_id) REFERENCES tokens(id) ON DELETE CASCADE
            );
"""
_REFERRALS_INDEXES = """
            CREATE INDEX IF NOT EXISTS idx_referrals_referrer ON referrals(referrer_id);
            CREATE INDEX IF NOT EXISTS idx_referrals_code ON referrals(code);
"""


class ConfigurationError(ValueError):
    pass


@dataclass(frozen=True)
class Settings:
    data_dir: Path
    database_path: Path
    server_host: str = ""
    server_port: int = 443
    server_name: str = ""
    reality_public_key: str = ""
    reality_short_id: str = ""
    xray_flow: str = "xtls-rprx-vision"
    xray_executable: str = ""
    xray_api_address: str = "127.0.0.1:62789"
    xray_inbound_tag: str = "in-443-tcp"
    # Second way in, for networks that only let web traffic through: VLESS over
    # WebSocket + TLS behind nginx, offered on several public ports.
    ws_inbound_tag: str = ""
    ws_host: str = ""
    ws_path: str = ""
    ws_ports: tuple[tuple[str, int], ...] = ()
    admin_user: str = ""
    admin_password_hash: str = ""
    admin_user_2: str = ""
    admin_password_hash_2: str = ""
    jwt_secret: str = ""
    jwt_hours: int = 12
    quota_sync_seconds: int = 60
    uplink_interface: str = ""
    ifb_interface: str = "ifb-nkc"
    require_shaping: bool = False
    public_site_url: str = "https://nkc-vpn.online"

    @classmethod
    def from_env(cls) -> "Settings":
        data_dir = Path(os.getenv("NKC_DATA_DIR", "/var/lib/nkc-vpn")).expanduser()
        database_path = Path(
            os.getenv("NKC_DATABASE_PATH", str(data_dir / "nkc.sqlite3"))
        ).expanduser()
        try:
            server_port = int(os.getenv("NKC_SERVER_PORT", "443"))
            jwt_hours = int(os.getenv("NKC_JWT_HOURS", "12"))
            sync_seconds = int(os.getenv("NKC_QUOTA_SYNC_SECONDS", "60"))
        except ValueError as exc:
            raise ConfigurationError("Port, JWT ou fréquence invalide") from exc
        if not 1 <= server_port <= 65535:
            raise ConfigurationError("NKC_SERVER_PORT hors limites")
        if not 10 <= sync_seconds <= 3600:
            raise ConfigurationError("NKC_QUOTA_SYNC_SECONDS doit être entre 10 et 3600")
        ws_path = os.getenv("NKC_WS_PATH", "").strip()
        if ws_path and (not ws_path.startswith("/") or any(c.isspace() for c in ws_path)):
            raise ConfigurationError("NKC_WS_PATH doit commencer par / et ne contenir aucun espace")
        return cls(
            data_dir=data_dir,
            database_path=database_path,
            server_host=os.getenv("NKC_SERVER_HOST", "").strip(),
            server_port=server_port,
            server_name=os.getenv("NKC_REALITY_SERVER_NAME", "").strip(),
            reality_public_key=os.getenv("NKC_REALITY_PUBLIC_KEY", "").strip(),
            reality_short_id=os.getenv("NKC_REALITY_SHORT_ID", "").strip(),
            xray_flow=os.getenv("NKC_XRAY_FLOW", "xtls-rprx-vision").strip(),
            xray_executable=os.getenv("NKC_XRAY_EXECUTABLE", "").strip(),
            xray_api_address=os.getenv("NKC_XRAY_API_ADDRESS", "127.0.0.1:62789").strip(),
            xray_inbound_tag=os.getenv("NKC_XRAY_INBOUND_TAG", "in-443-tcp").strip(),
            ws_inbound_tag=os.getenv("NKC_WS_INBOUND_TAG", "").strip(),
            ws_host=os.getenv("NKC_WS_HOST", "").strip(),
            ws_path=ws_path,
            ws_ports=parse_ws_ports(os.getenv("NKC_WS_PORTS", "orange:80,mtn:443")),
            admin_user=os.getenv("NKC_ADMIN_USER", "").strip(),
            admin_password_hash=os.getenv("NKC_ADMIN_PASSWORD_HASH", "").strip(),
            admin_user_2=os.getenv("NKC_ADMIN_USER_2", "").strip(),
            admin_password_hash_2=os.getenv("NKC_ADMIN_PASSWORD_HASH_2", "").strip(),
            jwt_secret=os.getenv("NKC_JWT_SECRET", "").strip(),
            jwt_hours=jwt_hours,
            quota_sync_seconds=sync_seconds,
            uplink_interface=os.getenv("NKC_UPLINK_INTERFACE", "").strip(),
            ifb_interface=os.getenv("NKC_IFB_INTERFACE", "ifb-nkc").strip(),
            require_shaping=os.getenv("NKC_REQUIRE_SHAPING", "0").strip() == "1",
            public_site_url=os.getenv("NKC_PUBLIC_SITE_URL", "https://nkc-vpn.online").strip(),
        )

    def validate_profile(self) -> None:
        missing = []
        if not self.server_host:
            missing.append("NKC_SERVER_HOST")
        if not self.server_name:
            missing.append("NKC_REALITY_SERVER_NAME")
        if not self.reality_public_key:
            missing.append("NKC_REALITY_PUBLIC_KEY")
        if not self.reality_short_id:
            missing.append("NKC_REALITY_SHORT_ID")
        if missing:
            raise ConfigurationError("Profil Xray incomplet: " + ", ".join(missing))

    @property
    def ws_enabled(self) -> bool:
        return bool(self.ws_inbound_tag and self.ws_host and self.ws_path and self.ws_ports)

    def ws_routes(self) -> list[dict[str, Any]]:
        """Ways in over WebSocket + TLS, one per public port (e.g. Orange on 80, MTN on 443)."""
        if not self.ws_enabled:
            return []
        return [
            {
                "id": name,
                "label": WS_ROUTE_LABELS.get(name, name.upper()),
                "protocol": "vless",
                "serverHost": self.ws_host,
                "serverPort": port,
                "flow": "",
                "security": "tls",
                "serverName": self.ws_host,
                "fingerprint": "chrome",
                "transport": "ws",
                "path": self.ws_path,
                "host": self.ws_host,
                "allowInsecure": False,
            }
            for name, port in self.ws_ports
        ]


WS_ROUTE_LABELS = {"orange": "Orange", "mtn": "MTN"}


def parse_ws_ports(raw: str) -> tuple[tuple[str, int], ...]:
    """« orange:80,mtn:443 » → (("orange", 80), ("mtn", 443))."""
    routes: list[tuple[str, int]] = []
    for item in raw.split(","):
        item = item.strip()
        if not item:
            continue
        name, sep, port_text = item.partition(":")
        name = name.strip().lower()
        if not sep or not re.fullmatch(r"[a-z0-9_-]{1,20}", name):
            raise ConfigurationError("NKC_WS_PORTS attend « nom:port,nom:port »")
        try:
            port = int(port_text)
        except ValueError:
            raise ConfigurationError("NKC_WS_PORTS : port invalide") from None
        if not 1 <= port <= 65535 or any(name == known for known, _ in routes):
            raise ConfigurationError("NKC_WS_PORTS : port hors limites ou nom en double")
        routes.append((name, port))
    return tuple(routes)


def normalize_token(raw: str) -> str:
    token = raw.strip().upper()
    if not TOKEN_PATTERN.fullmatch(token):
        raise ValueError("Format de token invalide")
    return token


def token_digest(token: str) -> str:
    return hashlib.sha256(token.replace("-", "").encode("utf-8")).hexdigest()


def legacy_token_digest(token: str) -> str:
    """Digest used by pre-canonical deployments that retained token hyphens."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def token_fingerprint(token: str) -> str:
    return f"{token[:7]}…{token[-4:]}"


def _device_digest(device_id: str, settings: Settings) -> str:
    if not settings.jwt_secret:
        raise ConfigurationError("NKC_JWT_SECRET est manquant")
    return hmac.new(
        settings.jwt_secret.encode(), device_id.encode("utf-8"), hashlib.sha256
    ).hexdigest()


def hash_password(password: str, salt: bytes | None = None) -> str:
    if len(password) < 12:
        raise ValueError("Le mot de passe administrateur doit contenir au moins 12 caractères")
    salt_bytes = salt or secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt_bytes, 310_000)
    return f"pbkdf2_sha256$310000${salt_bytes.hex()}${digest.hex()}"


def verify_password(password: str, encoded: str) -> bool:
    try:
        algorithm, iterations, salt_hex, expected = encoded.split("$", 3)
        if algorithm != "pbkdf2_sha256":
            return False
        actual = hashlib.pbkdf2_hmac(
            "sha256", password.encode(), bytes.fromhex(salt_hex), int(iterations)
        ).hex()
        return hmac.compare_digest(actual, expected)
    except (TypeError, ValueError):
        return False


def _b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def issue_jwt(subject: str, role: str, settings: Settings, device: str | None = None) -> str:
    if len(settings.jwt_secret) < 32:
        raise ConfigurationError("NKC_JWT_SECRET doit contenir au moins 32 caractères")
    now = int(time.time())
    header = _b64(b'{"alg":"HS256","typ":"JWT"}')
    payload_data: dict[str, Any] = {
        "sub": subject,
        "role": role,
        "iat": now,
        "exp": now + settings.jwt_hours * 3600,
    }
    if device:
        payload_data["device"] = device
    payload = _b64(json.dumps(payload_data, separators=(",", ":")).encode())
    signature = _b64(
        hmac.new(
            settings.jwt_secret.encode(), f"{header}.{payload}".encode(), hashlib.sha256
        ).digest()
    )
    return f"{header}.{payload}.{signature}"


def verify_jwt(token: str, settings: Settings, expected_role: str) -> dict[str, Any]:
    try:
        header, payload, signature = token.split(".", 2)
        header_data = json.loads(base64.urlsafe_b64decode(header + "=" * (-len(header) % 4)))
        if not isinstance(header_data, dict) or header_data.get("alg") != "HS256":
            raise ValueError
        expected = _b64(
            hmac.new(
                settings.jwt_secret.encode(),
                f"{header}.{payload}".encode(),
                hashlib.sha256,
            ).digest()
        )
        if not hmac.compare_digest(signature, expected):
            raise ValueError
        data = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        if int(data["exp"]) <= int(time.time()) or data.get("role") != expected_role:
            raise ValueError
        return data
    except (KeyError, ValueError, TypeError, json.JSONDecodeError, UnicodeDecodeError) as exc:
        raise HTTPException(status_code=401, detail="Session invalide ou expirée") from exc


def connect_database(path: Path) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    connection = sqlite3.connect(path, timeout=15)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys=ON")
    connection.execute("PRAGMA journal_mode=WAL")
    return connection


def _migrate_referrals(connection: sqlite3.Connection) -> None:
    """Create the referrals table, dropping the old one-referral-per-sponsor limit.

    `code` is the sponsor's own code, so UNIQUE(referrer_id, code) made the second
    referral of any sponsor fail.
    """
    existing = connection.execute(
        "SELECT sql FROM sqlite_master WHERE type='table' AND name='referrals'"
    ).fetchone()
    if existing is None or "UNIQUE(referrer_id, code)" not in existing[0]:
        connection.executescript(_REFERRALS_TABLE + _REFERRALS_INDEXES)
        return
    columns = (
        "id, referrer_id, referred_id, code, device_id, ip_address, status, "
        "created_at, validated_at, rewarded_at"
    )
    connection.executescript(
        "BEGIN IMMEDIATE;"
        "ALTER TABLE referrals RENAME TO referrals_before_migration;"
        + _REFERRALS_TABLE
        + f"INSERT INTO referrals({columns}) SELECT {columns} FROM referrals_before_migration;"
        "DROP TABLE referrals_before_migration;"
        + _REFERRALS_INDEXES
        + "COMMIT;"
    )


def initialize_database(path: Path) -> None:
    with connect_database(path) as connection:
        connection.executescript(
            """
            CREATE TABLE IF NOT EXISTS tokens (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                token_digest TEXT NOT NULL UNIQUE,
                token_fingerprint TEXT NOT NULL,
                plan_name TEXT NOT NULL DEFAULT '',
                total_gb REAL NOT NULL DEFAULT 0 CHECK(total_gb >= 0),
                used_gb REAL NOT NULL DEFAULT 0 CHECK(used_gb >= 0),
                bandwidth_mbps REAL,
                activated_at TEXT,
                expires_at TEXT,
                status TEXT NOT NULL DEFAULT 'unactivated',
                created_at TEXT NOT NULL,
                device_digest TEXT,
                device_bound_at TEXT,
                xray_uuid TEXT,
                xray_email TEXT UNIQUE,
                xray_mark INTEGER UNIQUE,
                last_uplink_bytes INTEGER NOT NULL DEFAULT 0,
                last_downlink_bytes INTEGER NOT NULL DEFAULT 0,
                xray_active INTEGER NOT NULL DEFAULT 0
            );
            CREATE INDEX IF NOT EXISTS idx_tokens_status ON tokens(status);
            CREATE INDEX IF NOT EXISTS idx_tokens_created ON tokens(created_at);
            CREATE TABLE IF NOT EXISTS usage_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                token_digest TEXT NOT NULL,
                upload_bytes INTEGER NOT NULL DEFAULT 0,
                download_bytes INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL,
                FOREIGN KEY(token_digest) REFERENCES tokens(token_digest) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS idx_usage_created ON usage_events(created_at);
            CREATE INDEX IF NOT EXISTS idx_usage_token ON usage_events(token_digest);
            CREATE TABLE IF NOT EXISTS admin_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                admin_user TEXT NOT NULL,
                action TEXT NOT NULL,
                token_fingerprint TEXT,
                created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS app_settings (
                setting_key TEXT PRIMARY KEY,
                setting_value TEXT NOT NULL
            );
            """
        )
        columns = {row[1] for row in connection.execute("PRAGMA table_info(tokens)")}
        if "referral_code" not in columns:
            connection.execute("ALTER TABLE tokens ADD COLUMN referral_code TEXT")
            connection.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_tokens_referral_code ON tokens(referral_code)")
        if "quota_policy" not in columns:
            connection.execute("ALTER TABLE tokens ADD COLUMN quota_policy TEXT NOT NULL DEFAULT 'suspend'")
        _migrate_referrals(connection)
        connection.execute(
            "INSERT OR IGNORE INTO app_settings(setting_key, setting_value) VALUES('quota_sync_seconds', ?)",
            ("60",),
        )
    try:
        path.chmod(0o600)
        path.parent.chmod(0o700)
    except OSError:
        # Permission hardening is best-effort on non-POSIX test environments.
        pass


class StatusRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)


class ClientSessionRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)
    deviceId: str = Field(min_length=16, max_length=256)


class ReferralCodeRequest(BaseModel):
    code: str = Field(min_length=8, max_length=32)


class AdminLoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=128)
    password: str = Field(min_length=1, max_length=256)


class AdminActivateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    token: str = Field(min_length=1, max_length=128)
    plan_name: str = Field(alias="planName", min_length=1, max_length=120)
    total_gb: float = Field(alias="totalGb", ge=0, le=100000)
    days: int = Field(gt=0, le=3650)
    bandwidth_mbps: float = Field(alias="bandwidthMbps", gt=0, le=100)


class AdminPlanRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    plan_name: str = Field(alias="planName", min_length=1, max_length=120)
    total_gb: float = Field(alias="totalGb", ge=0, le=100000)
    days: int = Field(gt=0, le=3650)
    bandwidth_mbps: float = Field(alias="bandwidthMbps", gt=0, le=100)


class AdminBandwidthRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    bandwidth_mbps: float = Field(alias="bandwidthMbps", gt=0, le=100)


class AdminQuotaPolicyRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    quota_policy: str = Field(alias="quotaPolicy")


class AdminSettingsRequest(BaseModel):
    quota_sync_seconds: int = Field(alias="quotaSyncSeconds", ge=10, le=3600)


class RateLimiter:
    """Sliding window kept in memory: the API runs as a single process."""

    def __init__(self, limit: int, window_seconds: float) -> None:
        self.limit = limit
        self.window = window_seconds
        self._hits: dict[str, list[float]] = {}
        self._lock = threading.Lock()

    def _recent(self, key: str, now: float) -> list[float]:
        return [hit for hit in self._hits.get(key, ()) if now - hit < self.window]

    def check(self, key: str) -> None:
        with self._lock:
            if len(self._recent(key, time.monotonic())) >= self.limit:
                raise HTTPException(status_code=429, detail="Trop de tentatives. Réessaie plus tard.")

    def hit(self, key: str) -> int:
        now = time.monotonic()
        with self._lock:
            if len(self._hits) > 10_000:
                self._hits = {k: r for k in self._hits if (r := self._recent(k, now))}
            recent = self._recent(key, now) + [now]
            self._hits[key] = recent
            return len(recent)

    def clear(self, key: str) -> None:
        with self._lock:
            self._hits.pop(key, None)


def _client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


def _bearer(authorization: str | None) -> str:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Session Bearer manquante")
    return authorization.removeprefix("Bearer ").strip()


def _status(row: sqlite3.Row, now: datetime | None = None) -> str:
    if row["status"] == "revoked":
        return "revoked"
    if not row["expires_at"]:
        return "unactivated"
    current = now or datetime.now(timezone.utc)
    try:
        expires = datetime.fromisoformat(row["expires_at"].replace("Z", "+00:00"))
        if expires.tzinfo is None:
            expires = expires.replace(tzinfo=timezone.utc)
    except ValueError:
        return "inactive"
    if current >= expires.astimezone(timezone.utc):
        return "expired"
    if row["status"] != "active":
        return "inactive"
    if row["total_gb"] < 500 and row["used_gb"] >= row["total_gb"]:
        return "throttled" if _quota_policy(row) == "throttle" else "quota_exhausted"
    return "active"


def _quota_policy(row: sqlite3.Row) -> str:
    value = row["quota_policy"] if "quota_policy" in row.keys() else None
    return value if value in QUOTA_POLICIES else "suspend"


def _served(row: sqlite3.Row) -> bool:
    """Whether the account may use the VPN: active, or slowed down after its quota."""
    return _status(row) in SERVED_STATUSES


def _rate(row: sqlite3.Row) -> float:
    """The speed limit to enforce now, in Mbit/s."""
    plan = float(row["bandwidth_mbps"] or 0)
    if _status(row) == "throttled":
        return min(plan, THROTTLE_MBPS) if plan > 0 else THROTTLE_MBPS
    return plan


def _entitlement(row: sqlite3.Row) -> dict[str, Any]:
    status = _status(row)
    total = float(row["total_gb"] or 0)
    used = float(row["used_gb"] or 0)
    unlimited = total >= 500
    return {
        "ok": status in SERVED_STATUSES,
        "status": status,
        "tokenFingerprint": row["token_fingerprint"],
        "planName": row["plan_name"] or None,
        "totalGb": total,
        "usedGb": used,
        "remainingGb": UNLIMITED_GB if unlimited and status == "active" else max(total - used, 0.0),
        "unlimited": unlimited,
        "bandwidthMbps": row["bandwidth_mbps"],
        "currentMbps": _rate(row) if status in SERVED_STATUSES else None,
        "quotaPolicy": _quota_policy(row),
        "throttleMbps": THROTTLE_MBPS,
        "expiresAt": row["expires_at"],
        "referralCode": row["referral_code"] if "referral_code" in row.keys() else None,
    }


def _new_referral_code(connection: sqlite3.Connection) -> str:
    for _ in range(20):
        code = "NKC-" + secrets.token_hex(3).upper()
        if connection.execute("SELECT 1 FROM tokens WHERE referral_code=?", (code,)).fetchone() is None:
            return code
    raise HTTPException(status_code=503, detail="Génération du code de parrainage impossible")


def _referral_link(site: str, code: str) -> str:
    return f"{site.rstrip('/')}/?ref={code}"


def _month_start() -> str:
    now = datetime.now(timezone.utc)
    return now.replace(day=1, hour=0, minute=0, second=0, microsecond=0).isoformat()


def _referral_stats(connection: sqlite3.Connection, token_id: int, site: str) -> dict[str, Any]:
    row = connection.execute("SELECT referral_code FROM tokens WHERE id=?", (token_id,)).fetchone()
    code = str(row[0]) if row and row[0] else ""
    items = connection.execute(
        "SELECT status, created_at, validated_at, rewarded_at FROM referrals WHERE referrer_id=? ORDER BY created_at DESC",
        (token_id,),
    ).fetchall()
    rewarded_month = connection.execute(
        "SELECT COUNT(*) FROM referrals WHERE referrer_id=? AND status='rewarded' AND rewarded_at>=?",
        (token_id, _month_start()),
    ).fetchone()[0]
    return {
        "code": code,
        "link": _referral_link(site, code) if code else None,
        "total": len(items),
        "active": sum(1 for item in items if item["status"] in ("validated", "rewarded")),
        "rewardsDays": int(rewarded_month) * 2,
        "rewardsDaysThisMonth": min(int(rewarded_month) * 2, 30),
        "monthlyCapDays": 30,
        "history": [
            {"status": item["status"], "createdAt": item["created_at"],
             "validatedAt": item["validated_at"], "rewardedAt": item["rewarded_at"]}
            for item in items
        ],
    }


def _admin_identity(settings: Settings, authorization: str | None) -> str:
    claims = verify_jwt(_bearer(authorization), settings, "admin")
    return str(claims["sub"])


def _client_identity(
    settings: Settings,
    database: Path,
    authorization: str | None,
) -> tuple[str, str, sqlite3.Row]:
    claims = verify_jwt(_bearer(authorization), settings, "client")
    digest = str(claims.get("sub", ""))
    device = str(claims.get("device", ""))
    with connect_database(database) as connection:
        row = connection.execute(
            "SELECT * FROM tokens WHERE token_digest=?", (digest,)
        ).fetchone()
    if row is None or not device or not hmac.compare_digest(row["device_digest"] or "", device):
        raise HTTPException(status_code=401, detail="Session client invalide")
    return digest, device, row


def _audit(connection: sqlite3.Connection, admin: str, action: str, fingerprint: str | None) -> None:
    connection.execute(
        "INSERT INTO admin_events(admin_user, action, token_fingerprint, created_at) VALUES(?, ?, ?, ?)",
        (admin, action, fingerprint, datetime.now(timezone.utc).isoformat()),
    )


def _rule_tags(email: str) -> tuple[str, str]:
    suffix = email.removeprefix("nkc_")
    return f"nkc-rule-{suffix}", f"nkc-out-{suffix}"


def _apply_shaping(settings: Settings, shaper: Any, mark: int, rate: float) -> bool:
    """Apply the plan's speed limit; returns False when the VPS cannot enforce it.

    A paying customer without a speed limit is preferable to no service, unless
    NKC_REQUIRE_SHAPING=1 says otherwise.
    """
    if shaper is None:
        if settings.require_shaping:
            raise ConfigurationError("Limiteur de débit serveur non configuré")
        return False
    try:
        shaper.apply(mark, rate)
        return True
    except Exception as exc:
        if settings.require_shaping:
            raise
        _LOG.warning("Speed limit not applied (%s); account served without it", type(exc).__name__)
        return False


def _remove_from_xray(email: str, xray: Any, shaper: Any) -> None:
    xray.remove_user(email)
    if shaper is not None:
        # The rule and its marked outbound only exist to carry the speed limit.
        rule_tag, outbound_tag = _rule_tags(email)
        xray.remove_routing_rule(rule_tag)
        xray.remove_outbound(outbound_tag)


def _provision(row: sqlite3.Row, settings: Settings, xray: Any, shaper: Any) -> bool:
    """Admit one account in Xray from a clean slate; returns whether it is speed limited."""
    email = str(row["xray_email"])
    mark = int(row["xray_mark"])
    rule_tag, outbound_tag = _rule_tags(email)
    # Leftovers of an earlier attempt would make the additions below fail.
    _remove_from_xray(email, xray, shaper)
    limited = False
    try:
        # Route and speed limit come first: the user is admitted last.
        if shaper is not None:
            xray.add_outbound(outbound_tag, mark)
            xray.add_routing_rule(rule_tag, email, outbound_tag)
        limited = _apply_shaping(settings, shaper, mark, _rate(row))
        xray.add_user(str(row["xray_uuid"]), email)
    except Exception:
        try:
            _remove_from_xray(email, xray, shaper)
            if limited:
                shaper.remove(mark)
        except Exception:
            _LOG.error("Xray rollback incomplete")
        raise
    return limited


def _deprovision(row: sqlite3.Row, xray: Any, shaper: Any) -> bool:
    if not row["xray_active"]:
        return True
    try:
        _remove_from_xray(str(row["xray_email"] or ""), xray, shaper)
    except Exception:
        # Do not include command output, UUID or token in logs/responses.
        return False
    if shaper is not None:
        try:
            shaper.remove(int(row["xray_mark"] or 0))
        except Exception as exc:
            # The account is already out of Xray: a stale class blocks nothing.
            _LOG.warning("Speed limit not removed (%s)", type(exc).__name__)
    return True


def _reconcile(rows: list[sqlite3.Row], settings: Settings, xray: Any, shaper: Any) -> None:
    """Re-admit accounts Xray forgot: it loses API-added users at every restart."""
    if not rows:
        return
    with _PROVISION_LOCK:
        try:
            known = xray.list_users()
        except Exception as exc:
            _LOG.warning("Xray user list unavailable (%s)", type(exc).__name__)
            return
        restored = 0
        for row in rows:
            if row["xray_email"] in known:
                continue
            try:
                _provision(row, settings, xray, shaper)
                restored += 1
            except Exception as exc:
                _LOG.error("Account not restored in Xray (%s)", type(exc).__name__)
        if restored:
            _LOG.info("%d account(s) restored in Xray", restored)


def _sync_usage(settings: Settings, database: Path, xray: Any, shaper: Any) -> None:
    if xray is None:
        return
    with connect_database(database) as connection:
        rows = connection.execute(
            "SELECT * FROM tokens WHERE xray_email IS NOT NULL AND xray_active=1 ORDER BY id"
        ).fetchall()
    if not rows:
        return
    counters: dict[str, int] | None = None
    try:
        counters = xray.query_stats("user>>>")
    except Exception as exc:
        # Expired and revoked accounts must still be cut off below.
        _LOG.warning("Xray counters unavailable (%s)", type(exc).__name__)
    to_disable: list[sqlite3.Row] = []
    to_keep: list[sqlite3.Row] = []
    to_slow: list[sqlite3.Row] = []
    now = datetime.now(timezone.utc).isoformat()
    with connect_database(database) as connection:
        connection.execute("BEGIN IMMEDIATE")
        for old in rows:
            row = connection.execute(
                "SELECT * FROM tokens WHERE id=?", (old["id"],)
            ).fetchone()
            if row is None or not row["xray_active"] or not row["xray_email"]:
                continue
            if counters is not None:
                prefix = f"user>>>{row['xray_email']}>>>traffic>>>"
                up = max(int(counters.get(prefix + "uplink", 0)), 0)
                down = max(int(counters.get(prefix + "downlink", 0)), 0)
                previous_up = int(row["last_uplink_bytes"] or 0)
                previous_down = int(row["last_downlink_bytes"] or 0)
                # Counter decrease means the Xray process restarted; count its new value.
                up_delta = up - previous_up if up >= previous_up else up
                down_delta = down - previous_down if down >= previous_down else down
                delta = up_delta + down_delta
                used = float(row["used_gb"]) + delta / BYTES_PER_GB
                connection.execute(
                    "UPDATE tokens SET last_uplink_bytes=?, last_downlink_bytes=?, used_gb=? WHERE id=?",
                    (up, down, used, row["id"]),
                )
                if delta > 0:
                    connection.execute(
                        "INSERT INTO usage_events(token_digest, upload_bytes, download_bytes, created_at) VALUES(?, ?, ?, ?)",
                        (row["token_digest"], up_delta, down_delta, now),
                    )
            updated = connection.execute(
                "SELECT * FROM tokens WHERE id=?", (row["id"],)
            ).fetchone()
            (to_keep if _served(updated) else to_disable).append(updated)
            if _served(updated) and _rate(updated) != _rate(row):
                to_slow.append(updated)
    for row in to_slow:
        # The quota just ran out on a "slow down" plan: same tunnel, lower speed.
        with _PROVISION_LOCK:
            try:
                _apply_shaping(settings, shaper, int(row["xray_mark"]), _rate(row))
            except Exception as exc:
                _LOG.error("Slow-down after quota not applied (%s)", type(exc).__name__)
    for row in to_disable:
        with _PROVISION_LOCK:
            removed = _deprovision(row, xray, shaper)
        if removed:
            with connect_database(database) as connection:
                connection.execute("UPDATE tokens SET xray_active=0 WHERE id=?", (row["id"],))
    _reconcile(to_keep, settings, xray, shaper)


def _reapply_shaping(settings: Settings, database: Path, shaper: Any) -> None:
    """Speed limits live in the kernel: after a host reset of tc, set them all again."""
    if shaper is None:
        return
    with connect_database(database) as connection:
        rows = connection.execute(
            "SELECT * FROM tokens WHERE xray_email IS NOT NULL AND xray_active=1 ORDER BY id"
        ).fetchall()
    applied = 0
    for row in rows:
        if not _served(row) or not row["xray_mark"]:
            continue
        with _PROVISION_LOCK:
            if _apply_shaping(settings, shaper, int(row["xray_mark"]), _rate(row)):
                applied += 1
    _LOG.info("Speed limit set for %d account(s)", applied)


def _quota_sync_seconds(database: Path, default: int) -> int:
    with connect_database(database) as connection:
        row = connection.execute(
            "SELECT setting_value FROM app_settings WHERE setting_key='quota_sync_seconds'"
        ).fetchone()
    try:
        value = int(row[0]) if row else default
    except (TypeError, ValueError):
        return default
    return min(max(value, 10), 3600)


def _is_loopback_api_address(value: str) -> bool:
    try:
        host, port_text = value.rsplit(":", 1)
        if host.startswith("[") and host.endswith("]"):
            host = host[1:-1]
        port = int(port_text)
        return 1 <= port <= 65535 and (
            host == "localhost" or ipaddress.ip_address(host).is_loopback
        )
    except (ValueError, TypeError):
        return False


async def _usage_worker(settings: Settings, database: Path, xray: Any, shaper: Any) -> None:
    while True:
        try:
            await asyncio.to_thread(_sync_usage, settings, database, xray, shaper)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            # Type only: never emit Xray output, UUID, or client token.
            _LOG.error("Usage synchronisation failed (%s)", type(exc).__name__)
        await asyncio.sleep(_quota_sync_seconds(database, settings.quota_sync_seconds))


def create_app(
    settings: Settings | None = None,
    *,
    xray_controller: Any | None = None,
    traffic_shaper: Any | None = None,
    run_usage_worker: bool = True,
) -> FastAPI:
    current = settings or Settings.from_env()
    if xray_controller is None and current.xray_executable and current.xray_api_address:
        if not _is_loopback_api_address(current.xray_api_address):
            raise ConfigurationError("L’API Xray doit écouter uniquement sur loopback")
        from .xray_control import XrayController

        xray_controller = XrayController(
            executable=current.xray_executable,
            api_address=current.xray_api_address,
            inbound_tag=current.xray_inbound_tag,
            flow=current.xray_flow,
            extra_inbound_tags=(current.ws_inbound_tag,) if current.ws_enabled else (),
        )
    if traffic_shaper is None and current.uplink_interface:
        from .traffic_shaper import LinuxTrafficShaper

        traffic_shaper = LinuxTrafficShaper(
            uplink_interface=current.uplink_interface,
            ifb_interface=current.ifb_interface,
        )

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        initialize_database(current.database_path)
        if run_usage_worker:
            await asyncio.to_thread(_reapply_shaping, current, current.database_path, traffic_shaper)
        task = None
        if run_usage_worker and xray_controller is not None:
            task = asyncio.create_task(
                _usage_worker(current, current.database_path, xray_controller, traffic_shaper)
            )
        try:
            yield
        finally:
            if task is not None:
                task.cancel()
                try:
                    await task
                except asyncio.CancelledError:
                    pass

    app = FastAPI(
        title="NKC VPN API",
        version="3.0.0-xray",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )
    app.state.settings = current
    login_failures = RateLimiter(LOGIN_MAX_FAILURES, LOGIN_WINDOW_SECONDS)
    session_requests = RateLimiter(SESSION_MAX_PER_MINUTE, 60)
    status_requests = RateLimiter(STATUS_MAX_PER_MINUTE, 60)

    @app.middleware("http")
    async def pwa_headers(request: Request, call_next):
        response = await call_next(request)
        if request.url.path.startswith("/app"):
            for name, value in PWA_HEADERS.items():
                response.headers.setdefault(name, value)
            if request.url.path.endswith(("/sw.js", "/", ".html", ".webmanifest")):
                # The service worker and the page must be checked again at each visit.
                response.headers["Cache-Control"] = "no-cache"
        return response

    @app.post("/v1/status")
    def client_status(body: StatusRequest, request: Request) -> dict[str, Any]:
        """Plan of a token, read only: used by the web app, binds no device."""
        address = _client_ip(request)
        status_requests.check(address)
        status_requests.hit(address)
        try:
            token = normalize_token(body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de jeton invalide") from exc
        with connect_database(current.database_path) as connection:
            row = connection.execute(
                "SELECT * FROM tokens WHERE token_digest IN (?, ?)",
                (token_digest(token), legacy_token_digest(token)),
            ).fetchone()
        if row is None:
            raise HTTPException(
                status_code=404,
                detail="Jeton inconnu. Ouvre d’abord l’application NKC VPN avec ce jeton.",
            )
        return {"ok": True, "entitlement": _entitlement(row)}

    @app.get("/v1/plans")
    def plans() -> dict[str, Any]:
        for path in PRICE_FILES:
            if path.is_file():
                data = json.loads(path.read_text(encoding="utf-8"))
                return {"ok": True, "plans": data.get("plans", [])}
        raise HTTPException(status_code=503, detail="Grille des forfaits indisponible")

    if PWA_DIRECTORY.is_dir():
        @app.get("/app", include_in_schema=False)
        def pwa_root() -> RedirectResponse:
            return RedirectResponse("/app/", status_code=308)

        app.mount("/app", StaticFiles(directory=PWA_DIRECTORY, html=True), name="pwa")

    @app.get("/health")
    def health() -> dict[str, Any]:
        return {
            "ok": True,
            "service": "nkc-vpn-api",
            "protocol": "vless-reality" if xray_controller is not None else "unconfigured",
            "routes": [name for name, _ in current.ws_ports] if current.ws_enabled else [],
        }

    @app.post("/v1/session")
    def client_session(body: ClientSessionRequest, request: Request) -> dict[str, Any]:
        address = _client_ip(request)
        session_requests.check(address)
        session_requests.hit(address)
        if len(current.jwt_secret) < 32:
            raise HTTPException(status_code=503, detail="API client non configurée")
        try:
            token = normalize_token(body.token)
            device = _device_digest(body.deviceId, current)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc
        digest = token_digest(token)
        legacy_digest = legacy_token_digest(token)
        now = datetime.now(timezone.utc).isoformat()
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute(
                "SELECT * FROM tokens WHERE token_digest=?", (digest,)
            ).fetchone()
            if row is None and legacy_digest != digest:
                row = connection.execute(
                    "SELECT * FROM tokens WHERE token_digest=?", (legacy_digest,)
                ).fetchone()
            if row is None:
                fingerprint = token_fingerprint(token)
                collision = connection.execute(
                    "SELECT id FROM tokens WHERE token_fingerprint=?", (fingerprint,)
                ).fetchone()
                if collision is not None:
                    raise HTTPException(status_code=409, detail="Collision de fingerprint; génère un nouveau token")
                referral_code = _new_referral_code(connection)
                connection.execute(
                    "INSERT INTO tokens(token_digest, token_fingerprint, status, created_at, device_digest, device_bound_at, referral_code) VALUES(?, ?, 'unactivated', ?, ?, ?, ?)",
                    (digest, fingerprint, now, device, now, referral_code),
                )
                row = connection.execute(
                    "SELECT * FROM tokens WHERE token_digest=?", (digest,)
                ).fetchone()
                if row is None or row["token_fingerprint"] != fingerprint:
                    raise HTTPException(status_code=500, detail="Token généré non retrouvé après insertion")
            elif row["device_digest"] and not hmac.compare_digest(row["device_digest"], device):
                raise HTTPException(status_code=409, detail="Ce compte est déjà lié à un autre téléphone. Demande à l’administrateur de le libérer.")
            elif not row["device_digest"]:
                connection.execute(
                    "UPDATE tokens SET device_digest=?, device_bound_at=? WHERE token_digest=?",
                    (device, now, digest),
                )
                row = connection.execute(
                    "SELECT * FROM tokens WHERE token_digest=?", (digest,)
                ).fetchone()
        access = issue_jwt(str(row["token_digest"]), "client", current, device)
        return {"ok": True, "accessToken": access, "tokenType": "Bearer", "entitlement": _entitlement(row)}

    @app.get("/v1/me")
    def client_me(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _, _, row = _client_identity(current, current.database_path, authorization)
        return {"ok": True, "entitlement": _entitlement(row)}

    @app.post("/api/referral/apply")
    def referral_apply(
        body: ReferralCodeRequest,
        authorization: str | None = Header(default=None),
    ) -> dict[str, Any]:
        digest, device, row = _client_identity(current, current.database_path, authorization)
        code = body.code.strip().upper()
        with connect_database(current.database_path) as connection:
            referrer = connection.execute(
                "SELECT id FROM tokens WHERE referral_code=?", (code,)
            ).fetchone()
            if referrer is None:
                raise HTTPException(status_code=404, detail="Code de parrainage invalide")
            if int(referrer[0]) == int(row["id"]):
                raise HTTPException(status_code=409, detail="Auto-parrainage interdit")
            if connection.execute(
                "SELECT 1 FROM referrals WHERE referred_id=?", (row["id"],)
            ).fetchone():
                raise HTTPException(status_code=409, detail="Ce compte a déjà un parrain")
            if connection.execute(
                "SELECT 1 FROM referrals WHERE device_id=?", (device,)
            ).fetchone():
                raise HTTPException(status_code=409, detail="Cet appareil a déjà utilisé un parrainage")
            now = datetime.now(timezone.utc).isoformat()
            connection.execute(
                "INSERT INTO referrals(referrer_id, referred_id, code, device_id, status, created_at) VALUES(?, ?, ?, ?, 'pending', ?)",
                (referrer[0], row["id"], code, device, now),
            )
        return {"ok": True, "status": "pending", "code": code}

    @app.post("/api/referral/validate")
    def referral_validate(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _, _, row = _client_identity(current, current.database_path, authorization)
        with connect_database(current.database_path) as connection:
            referral = connection.execute(
                "SELECT * FROM referrals WHERE referred_id=?", (row["id"],)
            ).fetchone()
            if referral is None:
                return {"ok": True, "status": "none", "rewarded": False}
            if referral["status"] == "rewarded":
                return {"ok": True, "status": "rewarded", "rewarded": False}
            if _status(row) != "active" or not row["xray_active"]:
                raise HTTPException(status_code=409, detail="Le filleul doit être actif et connecté au VPN")
            month_start = _month_start()
            rewarded_count = connection.execute(
                "SELECT COUNT(*) FROM referrals WHERE referrer_id=? AND status='rewarded' AND rewarded_at>=?",
                (referral["referrer_id"], month_start),
            ).fetchone()[0]
            now = datetime.now(timezone.utc).isoformat()
            connection.execute("BEGIN IMMEDIATE")
            connection.execute(
                "UPDATE tokens SET expires_at=datetime(expires_at, '+3 days') WHERE id=? AND expires_at IS NOT NULL",
                (row["id"],),
            )
            if rewarded_count * 2 < 30:
                connection.execute(
                    "UPDATE tokens SET expires_at=datetime(expires_at, '+2 days') WHERE id=? AND expires_at IS NOT NULL",
                    (referral["referrer_id"],),
                )
            connection.execute(
                "UPDATE referrals SET status='rewarded', validated_at=?, rewarded_at=? WHERE id=?",
                (now, now, referral["id"]),
            )
        return {"ok": True, "status": "rewarded", "rewarded": True, "filleulDays": 3, "parrainDays": 2 if rewarded_count * 2 < 30 else 0}

    @app.get("/api/referral/stats")
    def referral_stats(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _, _, row = _client_identity(current, current.database_path, authorization)
        with connect_database(current.database_path) as connection:
            return {"ok": True, **_referral_stats(connection, int(row["id"]), current.public_site_url)}

    @app.get("/api/referral/history")
    def referral_history(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _, _, row = _client_identity(current, current.database_path, authorization)
        with connect_database(current.database_path) as connection:
            stats = _referral_stats(connection, int(row["id"]), current.public_site_url)
        return {"ok": True, "items": stats["history"]}

    @app.post("/v1/profile")
    def client_profile(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        digest, _, row = _client_identity(current, current.database_path, authorization)
        entitlement = _entitlement(row)
        if entitlement["status"] not in SERVED_STATUSES:
            raise HTTPException(status_code=403, detail={"message": "Forfait inactif", "entitlement": entitlement})
        try:
            current.validate_profile()
        except ConfigurationError as exc:
            raise HTTPException(status_code=503, detail="Profil Xray non configuré") from exc
        if xray_controller is None:
            raise HTTPException(status_code=503, detail="Moteur Xray indisponible")

        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            locked = connection.execute(
                "SELECT * FROM tokens WHERE token_digest=?", (digest,)
            ).fetchone()
            if not _served(locked):
                raise HTTPException(status_code=403, detail="Forfait inactif")
            if not locked["xray_uuid"]:
                connection.execute(
                    "UPDATE tokens SET xray_uuid=?, xray_email=?, xray_mark=id WHERE id=?",
                    (str(uuid.uuid4()), f"nkc_{digest[:20]}", locked["id"]),
                )
                locked = connection.execute("SELECT * FROM tokens WHERE id=?", (locked["id"],)).fetchone()
            mark = int(locked["xray_mark"])
            if not 1 <= mark <= MAX_MARK:
                raise HTTPException(status_code=503, detail="Capacité de comptes dépassée")

        try:
            with _PROVISION_LOCK:
                # The database may say "active" while a restarted Xray forgot the account.
                if locked["xray_active"] and locked["xray_email"] in xray_controller.list_users():
                    limited = _apply_shaping(current, traffic_shaper, mark, _rate(locked))
                else:
                    limited = _provision(locked, current, xray_controller, traffic_shaper)
                with connect_database(current.database_path) as connection:
                    connection.execute("UPDATE tokens SET xray_active=1 WHERE id=?", (locked["id"],))
        except Exception as exc:
            _LOG.error("Provisioning failed (%s)", type(exc).__name__)
            raise HTTPException(status_code=503, detail="Provisionnement Xray indisponible") from None

        return {
            "ok": True,
            "profile": {
                "protocol": "vless",
                "serverHost": current.server_host,
                "serverPort": current.server_port,
                "uuid": str(locked["xray_uuid"]),
                "flow": current.xray_flow,
                "security": "reality",
                "serverName": current.server_name,
                "publicKey": current.reality_public_key,
                "shortId": current.reality_short_id,
                "fingerprint": "chrome",
                "transport": "tcp",
                "allowInsecure": False,
                "expiresAt": row["expires_at"],
                # Other ways in, same account. Older apps ignore this list.
                "routes": [
                    {**route, "uuid": str(locked["xray_uuid"])} for route in current.ws_routes()
                ],
            },
            "bandwidthLimited": limited,
            "entitlement": entitlement,
        }

    @app.post("/admin/login")
    def admin_login(body: AdminLoginRequest, request: Request) -> dict[str, Any]:
        attempt = f"{_client_ip(request)}|{body.username.strip().lower()}"
        login_failures.check(attempt)
        admins = (
            (current.admin_user, current.admin_password_hash),
            (current.admin_user_2, current.admin_password_hash_2),
        )
        if not any(username and password_hash for username, password_hash in admins) or len(current.jwt_secret) < 32:
            raise HTTPException(status_code=503, detail="Administration non configurée")
        admin_username = next(
            (
                username
                for username, password_hash in admins
                if username
                and password_hash
                and hmac.compare_digest(body.username.encode(), username.encode())
                and verify_password(body.password, password_hash)
            ),
            None,
        )
        if admin_username is None:
            failures = login_failures.hit(attempt)
            _LOG.warning("Admin login refused from %s (%d)", _client_ip(request), failures)
            raise HTTPException(status_code=401, detail="Identifiants invalides")
        login_failures.clear(attempt)
        return {
            "ok": True,
            "accessToken": issue_jwt(admin_username, "admin", current),
            "tokenType": "Bearer",
            "expiresHours": current.jwt_hours,
        }

    @app.get("/admin/tokens")
    def admin_tokens(
        authorization: str | None = Header(default=None),
        limit: int = Query(default=100, ge=1, le=500),
        offset: int = Query(default=0, ge=0),
    ) -> dict[str, Any]:
        _admin_identity(current, authorization)
        with connect_database(current.database_path) as connection:
            rows = connection.execute(
                "SELECT * FROM tokens ORDER BY created_at DESC LIMIT ? OFFSET ?",
                (limit, offset),
            ).fetchall()
            total = connection.execute("SELECT COUNT(*) FROM tokens").fetchone()[0]
        items = []
        for row in rows:
            item = _entitlement(row)
            item.update({"id": row["id"], "createdAt": row["created_at"], "activatedByAdmin": bool(row["activated_at"])})
            items.append(item)
        return {"ok": True, "items": items, "limit": limit, "offset": offset, "total": total}

    def activate_token(body: AdminActivateRequest, admin: str, token_id: int | None = None) -> dict[str, Any]:
        try:
            token = normalize_token(body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc
        if float(body.bandwidth_mbps) not in BANDWIDTH_CHOICES:
            raise HTTPException(status_code=400, detail="Palier de débit invalide")
        if not body.plan_name.strip():
            raise HTTPException(status_code=400, detail="Nom de forfait invalide")
        digest = token_digest(token)
        legacy_digest = legacy_token_digest(token)
        now = datetime.now(timezone.utc)
        expires = now + timedelta(days=body.days)
        fingerprint = token_fingerprint(token)
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute("SELECT * FROM tokens WHERE token_digest=?", (digest,)).fetchone()
            if row is None and legacy_digest != digest:
                row = connection.execute("SELECT * FROM tokens WHERE token_digest=?", (legacy_digest,)).fetchone()
            if row and row["status"] == "revoked":
                raise HTTPException(status_code=409, detail="Le token est révoqué; lever la révocation avant réactivation")
            if token_id is not None and row and int(row["id"]) != token_id:
                raise HTTPException(status_code=404, detail="Token administrateur introuvable")
            if row is None:
                collision = connection.execute(
                    "SELECT id FROM tokens WHERE token_fingerprint=?", (fingerprint,)
                ).fetchone()
                if collision is not None:
                    raise HTTPException(status_code=409, detail="Collision de fingerprint; génère un nouveau token")
            up = int(row["last_uplink_bytes"] or 0) if row else 0
            down = int(row["last_downlink_bytes"] or 0) if row else 0
            email = str(row["xray_email"] or "") if row else ""
        if row and email and xray_controller is not None:
            try:
                stats = xray_controller.query_stats(f"user>>>{email}>>>traffic>>>")
                up = int(stats.get(f"user>>>{email}>>>traffic>>>uplink", up))
                down = int(stats.get(f"user>>>{email}>>>traffic>>>downlink", down))
            except Exception:
                raise HTTPException(status_code=503, detail="Synchronisation du quota impossible") from None
        total_gb = UNLIMITED_GB if body.total_gb == 0 or body.total_gb >= 500 else float(body.total_gb)
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            if row is None:
                connection.execute(
                    """INSERT INTO tokens(token_digest, token_fingerprint, plan_name, total_gb, used_gb,
                        bandwidth_mbps, activated_at, expires_at, status, created_at, last_uplink_bytes, last_downlink_bytes)
                        VALUES(?, ?, ?, ?, 0, ?, ?, ?, 'active', ?, ?, ?)""",
                    (digest, fingerprint, body.plan_name.strip(), total_gb, body.bandwidth_mbps,
                     now.isoformat(), expires.isoformat(), now.isoformat(), up, down),
                )
                saved = connection.execute("SELECT * FROM tokens WHERE token_digest=?", (digest,)).fetchone()
            else:
                connection.execute(
                    """UPDATE tokens SET token_fingerprint=?, plan_name=?, total_gb=?, used_gb=0,
                        bandwidth_mbps=?, activated_at=?, expires_at=?, status='active',
                        last_uplink_bytes=?, last_downlink_bytes=? WHERE id=?""",
                    (fingerprint, body.plan_name.strip(), total_gb, body.bandwidth_mbps,
                     now.isoformat(), expires.isoformat(), up, down, row["id"]),
                )
                saved = connection.execute("SELECT * FROM tokens WHERE id=?", (row["id"],)).fetchone()
            if saved is None or saved["token_fingerprint"] != fingerprint:
                raise HTTPException(status_code=500, detail="Token non retrouvé après activation")
            _audit(connection, admin, "activate", fingerprint)
        if saved["xray_active"]:
            try:
                _apply_shaping(current, traffic_shaper, int(saved["xray_mark"]), float(body.bandwidth_mbps))
            except Exception:
                raise HTTPException(status_code=503, detail="Application du plafond de débit impossible") from None
        item = _entitlement(saved)
        item["id"] = saved["id"]
        return item

    @app.post("/admin/activate")
    def admin_activate(body: AdminActivateRequest, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        admin = _admin_identity(current, authorization)
        return {"ok": True, "token": activate_token(body, admin)}

    @app.post("/admin/tokens/{token_id}/activate")
    def admin_activate_by_id(token_id: int, body: AdminPlanRequest, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        admin = _admin_identity(current, authorization)
        with connect_database(current.database_path) as connection:
            row = connection.execute("SELECT token_digest, token_fingerprint FROM tokens WHERE id=?", (token_id,)).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Token administrateur introuvable")
        # The endpoint cannot recover the user's raw token from its digest. It delegates
        # to the shared activation implementation using the raw token supplied only to
        # the /admin/activate endpoint. Activation of an existing record uses its id.
        if not all((body.plan_name.strip(), int(body.bandwidth_mbps) in BANDWIDTH_CHOICES)):
            raise HTTPException(status_code=400, detail="Forfait ou débit invalide")
        now = datetime.now(timezone.utc)
        expires = now + timedelta(days=body.days)
        total = UNLIMITED_GB if body.total_gb == 0 or body.total_gb >= 500 else body.total_gb
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
            if row["status"] == "revoked":
                raise HTTPException(status_code=409, detail="Lever la révocation avant réactivation")
            connection.execute(
                "UPDATE tokens SET plan_name=?, total_gb=?, used_gb=0, bandwidth_mbps=?, activated_at=?, expires_at=?, status='active' WHERE id=?",
                (body.plan_name.strip(), total, body.bandwidth_mbps, now.isoformat(), expires.isoformat(), token_id),
            )
            _audit(connection, admin, "activate", row["token_fingerprint"])
            saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        if saved["xray_active"]:
            try:
                _apply_shaping(current, traffic_shaper, int(saved["xray_mark"]), float(body.bandwidth_mbps))
            except Exception:
                raise HTTPException(status_code=503, detail="Application du plafond de débit impossible") from None
        return {"ok": True, "token": _entitlement(saved)}

    @app.put("/admin/tokens/{token_id}/bandwidth")
    def admin_set_bandwidth(
        token_id: int, body: AdminBandwidthRequest, authorization: str | None = Header(default=None)
    ) -> dict[str, Any]:
        """Change only the speed limit of an account: quota, usage and expiry stay as they are."""
        admin = _admin_identity(current, authorization)
        if float(body.bandwidth_mbps) not in BANDWIDTH_CHOICES:
            raise HTTPException(status_code=400, detail="Débit invalide")
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
            if row is None:
                raise HTTPException(status_code=404, detail="Token administrateur introuvable")
            connection.execute("UPDATE tokens SET bandwidth_mbps=? WHERE id=?", (body.bandwidth_mbps, token_id))
            _audit(connection, admin, "bandwidth", row["token_fingerprint"])
            saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        applied = False
        if saved["xray_active"] and saved["xray_mark"] and _served(saved):
            with _PROVISION_LOCK:
                try:
                    applied = _apply_shaping(current, traffic_shaper, int(saved["xray_mark"]), _rate(saved))
                except Exception:
                    raise HTTPException(status_code=503, detail="Application du plafond de débit impossible") from None
        return {"ok": True, "applied": applied, "token": _entitlement(saved)}

    @app.put("/admin/tokens/{token_id}/quota-policy")
    def admin_set_quota_policy(
        token_id: int, body: AdminQuotaPolicyRequest, authorization: str | None = Header(default=None)
    ) -> dict[str, Any]:
        """Choose what happens when the data runs out: cut off, or slow down to THROTTLE_MBPS."""
        admin = _admin_identity(current, authorization)
        if body.quota_policy not in QUOTA_POLICIES:
            raise HTTPException(status_code=400, detail="Politique de quota invalide")
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
            if row is None:
                raise HTTPException(status_code=404, detail="Token administrateur introuvable")
            connection.execute("UPDATE tokens SET quota_policy=? WHERE id=?", (body.quota_policy, token_id))
            _audit(connection, admin, f"quota_policy_{body.quota_policy}", row["token_fingerprint"])
            saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        if saved["xray_active"] and saved["xray_mark"]:
            if _served(saved):
                with _PROVISION_LOCK:
                    try:
                        _apply_shaping(current, traffic_shaper, int(saved["xray_mark"]), _rate(saved))
                    except Exception:
                        raise HTTPException(status_code=503, detail="Application du plafond de débit impossible") from None
            elif xray_controller is not None:
                # Quota already used up and the plan now says "cut off".
                with _PROVISION_LOCK:
                    removed = _deprovision(saved, xray_controller, traffic_shaper)
                if removed:
                    with connect_database(current.database_path) as connection:
                        connection.execute("UPDATE tokens SET xray_active=0 WHERE id=?", (token_id,))
        return {"ok": True, "token": _entitlement(saved)}

    def change_token_status(token_id: int, admin: str, revoke: bool) -> dict[str, Any]:
        if revoke and xray_controller is not None:
            try:
                _sync_usage(current, current.database_path, xray_controller, traffic_shaper)
            except Exception:
                raise HTTPException(status_code=503, detail="Synchronisation du quota impossible") from None
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
            if row is None:
                raise HTTPException(status_code=404, detail="Token administrateur introuvable")
            if revoke:
                connection.execute("UPDATE tokens SET status='revoked' WHERE id=?", (token_id,))
                _audit(connection, admin, "revoke", row["token_fingerprint"])
                saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
            else:
                restored = "active" if row["expires_at"] else "unactivated"
                connection.execute("UPDATE tokens SET status=? WHERE id=?", (restored, token_id))
                _audit(connection, admin, "unrevoke", row["token_fingerprint"])
                saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        if revoke and saved["xray_active"] and _deprovision(saved, xray_controller, traffic_shaper):
            with connect_database(current.database_path) as connection:
                connection.execute("UPDATE tokens SET xray_active=0 WHERE id=?", (token_id,))
        return {"ok": True, "token": _entitlement(saved)}

    @app.post("/admin/tokens/{token_id}/revoke")
    def admin_revoke(token_id: int, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        return change_token_status(token_id, _admin_identity(current, authorization), True)

    @app.post("/admin/tokens/{token_id}/unrevoke")
    def admin_unrevoke(token_id: int, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        return change_token_status(token_id, _admin_identity(current, authorization), False)

    @app.post("/admin/tokens/{token_id}/reset-device")
    def admin_reset_device(token_id: int, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        admin = _admin_identity(current, authorization)
        with connect_database(current.database_path) as connection:
            row = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Token administrateur introuvable")
        if row["xray_active"] and not _deprovision(row, xray_controller, traffic_shaper):
            raise HTTPException(status_code=503, detail="Déconnexion de l’ancien appareil impossible")
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            connection.execute(
                """UPDATE tokens SET device_digest=NULL, device_bound_at=NULL,
                    xray_uuid=NULL, xray_email=NULL, xray_mark=NULL,
                    last_uplink_bytes=0, last_downlink_bytes=0, xray_active=0
                    WHERE id=?""",
                (token_id,),
            )
            _audit(connection, admin, "reset_device", row["token_fingerprint"])
            saved = connection.execute("SELECT * FROM tokens WHERE id=?", (token_id,)).fetchone()
        return {"ok": True, "deviceReset": True, "token": _entitlement(saved)}

    @app.get("/admin/settings")
    def admin_settings(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _admin_identity(current, authorization)
        return {"ok": True, "quotaSyncSeconds": _quota_sync_seconds(current.database_path, current.quota_sync_seconds)}

    @app.put("/admin/settings")
    def admin_update_settings(body: AdminSettingsRequest, authorization: str | None = Header(default=None)) -> dict[str, Any]:
        admin = _admin_identity(current, authorization)
        with connect_database(current.database_path) as connection:
            connection.execute(
                "INSERT INTO app_settings(setting_key, setting_value) VALUES('quota_sync_seconds', ?) ON CONFLICT(setting_key) DO UPDATE SET setting_value=excluded.setting_value",
                (str(body.quota_sync_seconds),),
            )
            _audit(connection, admin, "set_quota_sync_interval", None)
        return {"ok": True, "quotaSyncSeconds": body.quota_sync_seconds}

    @app.get("/admin/stats")
    def admin_stats(authorization: str | None = Header(default=None)) -> dict[str, Any]:
        _admin_identity(current, authorization)
        now = datetime.now(timezone.utc)
        day = (now - timedelta(days=1)).isoformat()
        week = (now - timedelta(days=7)).isoformat()
        with connect_database(current.database_path) as connection:
            all_tokens = connection.execute("SELECT * FROM tokens").fetchall()
            today = connection.execute("SELECT COALESCE(SUM(upload_bytes+download_bytes),0) FROM usage_events WHERE created_at>=?", (day,)).fetchone()[0]
            last_week = connection.execute("SELECT COALESCE(SUM(upload_bytes+download_bytes),0) FROM usage_events WHERE created_at>=?", (week,)).fetchone()[0]
        token_counts: dict[str, int] = {}
        for row in all_tokens:
            status = _status(row)
            token_counts[status] = token_counts.get(status, 0) + 1
        active = token_counts.get("active", 0) + token_counts.get("throttled", 0)
        return {
            "ok": True,
            "activeUsers": active,
            "tokens": token_counts,
            "gbConsumedDay": float(today) / BYTES_PER_GB,
            "gbConsumedWeek": float(last_week) / BYTES_PER_GB,
            "quotaSyncSeconds": _quota_sync_seconds(current.database_path, current.quota_sync_seconds),
        }

    @app.get("/admin/export.csv")
    def admin_export(authorization: str | None = Header(default=None)) -> Response:
        _admin_identity(current, authorization)
        with connect_database(current.database_path) as connection:
            rows = connection.execute("SELECT * FROM tokens ORDER BY created_at DESC").fetchall()
        lines = ["token_fingerprint;created_at;status;plan;quota_gb;used_gb;bandwidth_mbps;expires_at"]
        for row in rows:
            values = [
                str(row["token_fingerprint"]), str(row["created_at"]), _status(row),
                str(row["plan_name"] or ""), str(row["total_gb"]), str(row["used_gb"]),
                str(row["bandwidth_mbps"] or ""), str(row["expires_at"] or ""),
            ]
            lines.append(";".join(value.replace(";", " ").replace("\n", " ") for value in values))
        return Response("\ufeff" + "\n".join(lines), media_type="text/csv; charset=utf-8", headers={"Content-Disposition": "attachment; filename=nkc-tokens.csv"})

    return app


settings = Settings.from_env()
app = create_app(settings)

__all__ = [
    "ConfigurationError", "Settings", "app", "create_app", "initialize_database",
    "connect_database", "normalize_token", "token_digest", "hash_password",
    "verify_password", "issue_jwt", "verify_jwt", "_sync_usage",
]
