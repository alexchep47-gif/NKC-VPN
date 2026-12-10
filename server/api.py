"""Backend NKC VPN, tranche 1.

Cette tranche fournit les fondations testables du service. Elle ne déploie
aucune configuration et ne contient aucun secret.
"""

from __future__ import annotations

import hashlib
import hmac
import base64
import ipaddress
import json
import os
import re
import secrets
import sqlite3
import time
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Final

from fastapi import FastAPI, Header, HTTPException, Response
from pydantic import BaseModel, Field

from .wireguard import (
    PeerConfig,
    WireGuardError,
    allocate_client_ip,
    apply_peer,
    normalize_public_key,
    peer_state,
    remove_peer,
)

TOKEN_PATTERN: Final[re.Pattern[str]] = re.compile(
    r"^NKC(?:-[A-Z0-9]{4}){6}$"
)


class ConfigurationError(ValueError):
    """Configuration serveur absente ou invalide."""


@dataclass(frozen=True)
class Settings:
    data_dir: Path
    api_key: str
    server_host: str
    server_port: int
    protocol: str
    database_path: Path
    admin_user: str = ""
    admin_password_hash: str = ""
    jwt_secret: str = ""
    jwt_hours: int = 12
    wireguard_interface: str = ""
    wireguard_network: str = ""
    wireguard_server_address: str = ""
    wireguard_server_public_key: str = ""

    @classmethod
    def from_env(cls) -> "Settings":
        data_dir = Path(os.getenv("NKC_DATA_DIR", "/root/nkc_api")).expanduser()
        api_key = os.getenv("NKC_API_KEY", "").strip()
        server_host = os.getenv("NKC_SERVER_HOST", "").strip()
        protocol = os.getenv("NKC_PROTOCOL", "").strip().lower()
        raw_port = os.getenv("NKC_SERVER_PORT", "").strip()

        if raw_port:
            try:
                server_port = int(raw_port)
            except ValueError as exc:
                raise ConfigurationError("NKC_SERVER_PORT doit être un entier") from exc
            if not 1 <= server_port <= 65535:
                raise ConfigurationError("NKC_SERVER_PORT est hors limites")
        else:
            server_port = 0

        database_path = Path(
            os.getenv("NKC_DATABASE_PATH", str(data_dir / "nkc.sqlite3"))
        ).expanduser()
        raw_jwt_hours = os.getenv("NKC_JWT_HOURS", "12").strip()
        try:
            jwt_hours = int(raw_jwt_hours)
        except ValueError as exc:
            raise ConfigurationError("NKC_JWT_HOURS doit être un entier") from exc
        if not 1 <= jwt_hours <= 168:
            raise ConfigurationError("NKC_JWT_HOURS est hors limites")
        return cls(
            data_dir=data_dir,
            api_key=api_key,
            server_host=server_host,
            server_port=server_port,
            protocol=protocol,
            database_path=database_path,
            admin_user=os.getenv("NKC_ADMIN_USER", "").strip(),
            admin_password_hash=os.getenv("NKC_ADMIN_PASSWORD_HASH", "").strip(),
            jwt_secret=os.getenv("NKC_JWT_SECRET", "").strip(),
            jwt_hours=jwt_hours,
            wireguard_interface=os.getenv("NKC_WIREGUARD_INTERFACE", "").strip(),
            wireguard_network=os.getenv("NKC_WIREGUARD_NETWORK", "").strip(),
            wireguard_server_address=os.getenv("NKC_WIREGUARD_SERVER_ADDRESS", "").strip(),
            wireguard_server_public_key=os.getenv("NKC_WIREGUARD_SERVER_PUBLIC_KEY", "").strip(),
        )

    def validate_for_wireguard(self) -> None:
        missing: list[str] = []
        if not self.server_host:
            missing.append("NKC_SERVER_HOST")
        if not self.server_port:
            missing.append("NKC_SERVER_PORT")
        if self.protocol != "wireguard":
            raise ConfigurationError("NKC_PROTOCOL doit être wireguard")
        if not self.wireguard_interface:
            missing.append("NKC_WIREGUARD_INTERFACE")
        if not self.wireguard_network:
            missing.append("NKC_WIREGUARD_NETWORK")
        if not self.wireguard_server_public_key:
            missing.append("NKC_WIREGUARD_SERVER_PUBLIC_KEY")
        if missing:
            raise ConfigurationError("Configuration manquante: " + ", ".join(missing))


def normalize_token(raw: str) -> str:
    token = raw.strip().upper()
    if not TOKEN_PATTERN.fullmatch(token):
        raise ValueError("Format de token invalide")
    return token


def token_digest(token: str) -> str:
    """Empreinte non réversible utilisée pour les recherches et journaux."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def hash_password(password: str, salt: str | None = None) -> str:
    if not password or len(password) < 12:
        raise ValueError("Le mot de passe administrateur doit contenir 12 caractères")
    salt_bytes = bytes.fromhex(salt) if salt else secrets.token_bytes(16)
    derived = hashlib.pbkdf2_hmac("sha256", password.encode(), salt_bytes, 240_000)
    return f"pbkdf2_sha256$240000${salt_bytes.hex()}${derived.hex()}"


def verify_password(password: str, encoded: str) -> bool:
    try:
        algorithm, rounds, salt_hex, digest_hex = encoded.split("$", 3)
        if algorithm != "pbkdf2_sha256":
            return False
        derived = hashlib.pbkdf2_hmac(
            "sha256", password.encode(), bytes.fromhex(salt_hex), int(rounds)
        )
        return hmac.compare_digest(derived.hex(), digest_hex)
    except (TypeError, ValueError):
        return False


def _b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode()


def issue_jwt(subject: str, settings: Settings) -> str:
    if not settings.jwt_secret:
        raise ConfigurationError("NKC_JWT_SECRET est manquant")
    header = _b64(b'{"alg":"HS256","typ":"JWT"}')
    payload = _b64(json.dumps({"sub": subject, "exp": int(time.time()) + settings.jwt_hours * 3600}, separators=(",", ":")).encode())
    signature = _b64(hmac.new(settings.jwt_secret.encode(), f"{header}.{payload}".encode(), hashlib.sha256).digest())
    return f"{header}.{payload}.{signature}"


def verify_jwt(token: str, settings: Settings) -> str:
    try:
        header, payload, signature = token.split(".", 2)
        expected = _b64(hmac.new(settings.jwt_secret.encode(), f"{header}.{payload}".encode(), hashlib.sha256).digest())
        if not hmac.compare_digest(signature, expected):
            raise ValueError
        data = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        if int(data["exp"]) <= int(time.time()):
            raise ValueError
        return str(data["sub"])
    except (KeyError, ValueError, TypeError, json.JSONDecodeError, UnicodeDecodeError) as exc:
        raise HTTPException(status_code=401, detail="Session administrateur invalide") from exc


def calculate_remaining_gb(total_gb: float, used_gb: float) -> float:
    if total_gb < 0 or used_gb < 0:
        raise ValueError("Le quota ne peut pas être négatif")
    return round(max(total_gb - used_gb, 0.0), 6)


def quota_status(total_gb: float, used_gb: float, expires_at: datetime, now: datetime | None = None) -> str:
    current = now or datetime.now(timezone.utc)
    expiry = expires_at.astimezone(timezone.utc)
    if current >= expiry:
        return "expired"
    if calculate_remaining_gb(total_gb, used_gb) <= 0:
        return "quota_exhausted"
    return "active"


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def parse_utc(value: str) -> datetime:
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


def connect_database(path: Path) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path, timeout=15)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    connection.execute("PRAGMA journal_mode = WAL")
    return connection


def initialize_database(path: Path) -> None:
    with connect_database(path) as connection:
        connection.executescript(
            """
            CREATE TABLE IF NOT EXISTS tokens (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                token_digest TEXT NOT NULL UNIQUE,
                token_fingerprint TEXT NOT NULL,
                plan_name TEXT NOT NULL,
                total_gb REAL NOT NULL CHECK(total_gb >= 0),
                used_gb REAL NOT NULL DEFAULT 0 CHECK(used_gb >= 0),
                activated_at TEXT,
                expires_at TEXT,
                status TEXT NOT NULL DEFAULT 'invalid',
                created_at TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_tokens_status ON tokens(status);
            CREATE INDEX IF NOT EXISTS idx_tokens_expires ON tokens(expires_at);

            CREATE TABLE IF NOT EXISTS usage_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                token_digest TEXT NOT NULL,
                download_gb REAL NOT NULL DEFAULT 0 CHECK(download_gb >= 0),
                upload_gb REAL NOT NULL DEFAULT 0 CHECK(upload_gb >= 0),
                source TEXT NOT NULL,
                created_at TEXT NOT NULL,
                FOREIGN KEY(token_digest) REFERENCES tokens(token_digest)
            );
            CREATE INDEX IF NOT EXISTS idx_usage_token ON usage_events(token_digest);

            CREATE TABLE IF NOT EXISTS admin_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                admin_user TEXT NOT NULL,
                action TEXT NOT NULL,
                token_fingerprint TEXT,
                created_at TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_admin_events_created ON admin_events(created_at);

            CREATE TABLE IF NOT EXISTS wireguard_peers (
                token_digest TEXT PRIMARY KEY,
                public_key TEXT NOT NULL UNIQUE,
                client_address TEXT NOT NULL UNIQUE,
                created_at TEXT NOT NULL,
                FOREIGN KEY(token_digest) REFERENCES tokens(token_digest) ON DELETE CASCADE
            );
            """
        )


class TokenRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)


class AdminLoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=128)
    password: str = Field(min_length=1, max_length=256)


class AdminActivateRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)
    planName: str = Field(min_length=1, max_length=120)
    totalGb: float = Field(gt=0, le=100000)
    days: int = Field(gt=0, le=3650)


class AdminRevokeRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)


class WireGuardPeerRequest(BaseModel):
    token: str = Field(min_length=1, max_length=128)
    publicKey: str = Field(min_length=1, max_length=128)


def _check_api_key(settings: Settings, authorization: str | None) -> None:
    if not settings.api_key:
        return
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Clé API manquante")
    supplied = authorization.removeprefix("Bearer ").strip()
    if not hmac.compare_digest(supplied, settings.api_key):
        raise HTTPException(status_code=401, detail="Clé API invalide")


def _require_admin(settings: Settings, authorization: str | None) -> str:
    if not settings.jwt_secret:
        raise HTTPException(status_code=503, detail="Administration non configurée")
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Session administrateur manquante")
    return verify_jwt(authorization.removeprefix("Bearer ").strip(), settings)


def _wireguard_public_config(settings: Settings) -> dict[str, object] | None:
    if settings.protocol != "wireguard" or not settings.server_host or not settings.server_port:
        return None
    return {
        "protocol": "wireguard",
        "serverHost": settings.server_host,
        "serverPort": settings.server_port,
        "serverPublicKey": settings.wireguard_server_public_key,
        "dns": ["1.1.1.1", "8.8.8.8"],
        "mtu": 1280,
        "allowedIps": ["0.0.0.0/0"],
        "persistentKeepalive": 25,
    }


def _peer_response(settings: Settings, client_address: str) -> dict[str, object]:
    config = _wireguard_public_config(settings)
    if config is None:
        raise HTTPException(status_code=503, detail="WireGuard non configuré")
    return {"ok": True, "wireguard": {**config, "clientAddress": client_address}}


def _active_token_in_connection(
    connection: sqlite3.Connection, token: str
) -> tuple[str, str]:
    """Vérifie l’entitlement pendant le verrou SQLite, avant toute commande WG."""
    try:
        normalized = normalize_token(token)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Format de token invalide") from exc
    digest = token_digest(normalized)
    row = connection.execute(
        "SELECT status, total_gb, used_gb, expires_at FROM tokens WHERE token_digest=?",
        (digest,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Token inconnu")
    if row["status"] == "revoked":
        raise HTTPException(status_code=410, detail="Token révoqué")
    if not row["expires_at"]:
        raise HTTPException(status_code=409, detail="Token non activé")
    try:
        active = row["status"] == "active" and quota_status(
            row["total_gb"], row["used_gb"], parse_utc(row["expires_at"])
        ) == "active"
    except (ValueError, TypeError):
        active = False
    if not active:
        raise HTTPException(status_code=410, detail="Entitlement inactif")
    return normalized, digest


def _remove_stored_peer(
    connection: sqlite3.Connection,
    token_digest_value: str,
    interface: str,
    runner: object | None,
) -> bool:
    row = connection.execute(
        "SELECT token_digest, public_key FROM wireguard_peers WHERE token_digest=?",
        (token_digest_value,),
    ).fetchone()
    if row is None:
        return False
    remove_peer(interface, row["public_key"], runner=runner)
    connection.execute(
        "DELETE FROM wireguard_peers WHERE token_digest=?", (token_digest_value,)
    )
    return True


def _entitlement(settings: Settings, token: str) -> dict[str, object]:
    normalized = normalize_token(token)
    with connect_database(settings.database_path) as connection:
        row = connection.execute(
            "SELECT * FROM tokens WHERE token_digest = ?", (token_digest(normalized),)
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail={"ok": False, "status": "invalid", "message": "Token inconnu"})
    if row["status"] == "revoked":
        raise HTTPException(status_code=410, detail={"ok": False, "status": "revoked", "message": "Token révoqué"})
    if not row["expires_at"]:
        raise HTTPException(status_code=409, detail="Token non activé")
    expires_at = parse_utc(row["expires_at"])
    status = quota_status(row["total_gb"], row["used_gb"], expires_at)
    remaining = calculate_remaining_gb(row["total_gb"], row["used_gb"])
    result: dict[str, object] = {
        "ok": status == "active",
        "token": normalized,
        "status": status,
        "planName": row["plan_name"],
        "totalGb": row["total_gb"],
        "usedGb": row["used_gb"],
        "remainingGb": remaining,
        "expiresAt": expires_at.isoformat(),
        "wireguard": _wireguard_public_config(settings),
    }
    if status == "expired":
        raise HTTPException(status_code=410, detail=result)
    if status == "quota_exhausted":
        raise HTTPException(status_code=410, detail=result)
    return result


def create_app(settings: Settings | None = None, wg_runner: object | None = None) -> FastAPI:
    current = settings or Settings.from_env()

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        initialize_database(current.database_path)
        yield

    app = FastAPI(
        title="NKC VPN API",
        version="2.6.0",
        docs_url=None,
        redoc_url=None,
        lifespan=lifespan,
    )
    app.state.settings = current

    @app.get("/health")
    def health() -> dict[str, object]:
        return {"ok": True, "service": "nkc-vpn-api", "protocol": current.protocol or "unconfigured"}

    @app.post("/activate")
    def activate(body: TokenRequest, authorization: str | None = Header(default=None)) -> dict[str, object]:
        _check_api_key(current, authorization)
        try:
            return _entitlement(current, body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc

    @app.get("/status")
    def status(token: str, authorization: str | None = Header(default=None)) -> dict[str, object]:
        _check_api_key(current, authorization)
        try:
            return _entitlement(current, token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc

    @app.post("/wireguard/peers", status_code=201)
    def provision_wireguard_peer(
        body: WireGuardPeerRequest,
        response: Response,
        authorization: str | None = Header(default=None),
    ) -> dict[str, object]:
        _check_api_key(current, authorization)
        try:
            normalized_key = normalize_public_key(body.publicKey)
        except WireGuardError as exc:
            raise HTTPException(status_code=400, detail="Clé publique WireGuard invalide") from exc

        try:
            current.validate_for_wireguard()
            normalize_public_key(current.wireguard_server_public_key)
            network = ipaddress.ip_network(current.wireguard_network, strict=True)
            reserved_ip = current.wireguard_server_address or str(next(network.hosts()))
            reserved_ip = str(ipaddress.ip_interface(reserved_ip).ip)
            if network.version != 4 or ipaddress.ip_address(reserved_ip) not in network:
                raise ValueError
        except (ConfigurationError, WireGuardError, ValueError, StopIteration) as exc:
            raise HTTPException(status_code=503, detail="WireGuard non configuré") from exc

        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            _, digest = _active_token_in_connection(connection, body.token)
            linked = connection.execute(
                "SELECT public_key, client_address FROM wireguard_peers WHERE token_digest=?",
                (digest,),
            ).fetchone()
            if linked is not None:
                if linked["public_key"] != normalized_key:
                    raise HTTPException(status_code=409, detail="Token déjà lié à une autre clé")
                response.status_code = 200
                return _peer_response(current, linked["client_address"])

            key_owner = connection.execute(
                "SELECT token_digest FROM wireguard_peers WHERE public_key=?",
                (normalized_key,),
            ).fetchone()
            if key_owner is not None:
                raise HTTPException(status_code=409, detail="Clé déjà liée à un autre token")
            try:
                existing_keys, existing_addresses = peer_state(
                    current.wireguard_interface, runner=wg_runner
                )
                if normalized_key in existing_keys:
                    raise HTTPException(status_code=409, detail="Clé WireGuard déjà présente")
                database_addresses = {
                    row[0]
                    for row in connection.execute(
                        "SELECT client_address FROM wireguard_peers"
                    ).fetchall()
                }
                allocated = allocate_client_ip(
                    current.wireguard_network,
                    database_addresses | existing_addresses,
                    reserved_ip=reserved_ip,
                )
                client_address = f"{ipaddress.ip_interface(allocated).ip}/32"
                apply_peer(
                    current.wireguard_interface,
                    PeerConfig(normalized_key, client_address),
                    runner=wg_runner,
                )
                try:
                    connection.execute(
                        "INSERT INTO wireguard_peers (token_digest, public_key, client_address, created_at) VALUES (?, ?, ?, ?)",
                        (digest, normalized_key, client_address, utc_now_iso()),
                    )
                except sqlite3.IntegrityError as exc:
                    # N’enlever que le peer que cette opération vient d’ajouter.
                    remove_peer(current.wireguard_interface, normalized_key, runner=wg_runner)
                    raise HTTPException(status_code=409, detail="Peer déjà provisionné") from exc
            except HTTPException:
                raise
            except (RuntimeError, WireGuardError, sqlite3.Error) as exc:
                raise HTTPException(status_code=503, detail="Opération WireGuard indisponible") from exc
            return _peer_response(current, client_address)

    @app.delete("/wireguard/peers")
    def delete_wireguard_peer(
        body: TokenRequest,
        authorization: str | None = Header(default=None),
    ) -> dict[str, object]:
        _check_api_key(current, authorization)
        try:
            normalized = normalize_token(body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc
        digest = token_digest(normalized)
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            try:
                removed = _remove_stored_peer(
                    connection, digest, current.wireguard_interface, wg_runner
                )
            except (RuntimeError, WireGuardError, sqlite3.Error) as exc:
                raise HTTPException(status_code=503, detail="Suppression WireGuard impossible") from exc
        return {"ok": True, "removed": removed}

    @app.post("/admin/login")
    def admin_login(body: AdminLoginRequest) -> dict[str, object]:
        if not current.admin_user or not current.admin_password_hash or not current.jwt_secret:
            raise HTTPException(status_code=503, detail="Administration non configurée")
        if not hmac.compare_digest(body.username, current.admin_user) or not verify_password(
            body.password, current.admin_password_hash
        ):
            raise HTTPException(status_code=401, detail="Identifiants invalides")
        return {
            "ok": True,
            "access_token": issue_jwt(current.admin_user, current),
            "token_type": "bearer",
            "expires_hours": current.jwt_hours,
        }

    @app.post("/admin/activate")
    def admin_activate(
        body: AdminActivateRequest,
        authorization: str | None = Header(default=None),
    ) -> dict[str, object]:
        admin = _require_admin(current, authorization)
        try:
            normalized = normalize_token(body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc
        now = datetime.now(timezone.utc)
        expires = now + timedelta(days=body.days)
        digest = token_digest(normalized)
        fingerprint = f"{normalized[:7]}…{normalized[-4:]}"
        with connect_database(current.database_path) as connection:
            connection.execute(
                """INSERT INTO tokens
                (token_digest, token_fingerprint, plan_name, total_gb, used_gb,
                 activated_at, expires_at, status, created_at)
                VALUES (?, ?, ?, ?, 0, ?, ?, 'active', ?)
                ON CONFLICT(token_digest) DO UPDATE SET
                    token_fingerprint=excluded.token_fingerprint,
                    plan_name=excluded.plan_name,
                    total_gb=excluded.total_gb,
                    used_gb=0,
                    activated_at=excluded.activated_at,
                    expires_at=excluded.expires_at,
                    status='active'""",
                (digest, fingerprint, body.planName.strip(), body.totalGb,
                 now.isoformat(), expires.isoformat(), now.isoformat()),
            )
            connection.execute(
                "INSERT INTO admin_events (admin_user, action, token_fingerprint, created_at) VALUES (?, ?, ?, ?)",
                (admin, "activate", fingerprint, now.isoformat()),
            )
        result = _entitlement(current, normalized)
        result["admin"] = admin
        return result

    @app.post("/admin/revoke")
    def admin_revoke(
        body: AdminRevokeRequest,
        authorization: str | None = Header(default=None),
    ) -> dict[str, object]:
        admin = _require_admin(current, authorization)
        try:
            normalized = normalize_token(body.token)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Format de token invalide") from exc
        with connect_database(current.database_path) as connection:
            connection.execute("BEGIN IMMEDIATE")
            digest = token_digest(normalized)
            row = connection.execute(
                "SELECT status FROM tokens WHERE token_digest=?", (digest,)
            ).fetchone()
            if row is None:
                raise HTTPException(status_code=404, detail="Token inconnu")
            connection.execute("UPDATE tokens SET status='revoked' WHERE token_digest=?", (digest,))
            try:
                _remove_stored_peer(
                    connection, digest, current.wireguard_interface, wg_runner
                )
            except (RuntimeError, WireGuardError, sqlite3.Error) as exc:
                raise HTTPException(status_code=503, detail="Suppression WireGuard impossible") from exc
            if row["status"] != "revoked":
                connection.execute(
                    "INSERT INTO admin_events (admin_user, action, token_fingerprint, created_at) VALUES (?, ?, ?, ?)",
                    (admin, "revoke", f"{normalized[:7]}…{normalized[-4:]}", utc_now_iso()),
                )
        return {"ok": True, "status": "revoked"}

    @app.get("/admin/tokens")
    def admin_tokens(
        authorization: str | None = Header(default=None),
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, object]:
        _require_admin(current, authorization)
        safe_limit = min(max(limit, 1), 100)
        safe_offset = max(offset, 0)
        with connect_database(current.database_path) as connection:
            rows = connection.execute(
                """SELECT token_fingerprint, plan_name, total_gb, used_gb,
                   expires_at, status, created_at FROM tokens
                   ORDER BY created_at DESC LIMIT ? OFFSET ?""",
                (safe_limit, safe_offset),
            ).fetchall()
        return {"ok": True, "items": [dict(row) for row in rows], "limit": safe_limit, "offset": safe_offset}

    @app.get("/admin/historique")
    def admin_historique(
        authorization: str | None = Header(default=None),
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, object]:
        _require_admin(current, authorization)
        safe_limit = min(max(limit, 1), 100)
        safe_offset = max(offset, 0)
        with connect_database(current.database_path) as connection:
            rows = connection.execute(
                """SELECT admin_user, action, token_fingerprint, created_at
                   FROM admin_events ORDER BY created_at DESC LIMIT ? OFFSET ?""",
                (safe_limit, safe_offset),
            ).fetchall()
        return {"ok": True, "items": [dict(row) for row in rows], "limit": safe_limit, "offset": safe_offset}

    @app.get("/admin/stats")
    def admin_stats(authorization: str | None = Header(default=None)) -> dict[str, object]:
        _require_admin(current, authorization)
        with connect_database(current.database_path) as connection:
            counts = connection.execute(
                "SELECT status, COUNT(*) AS count FROM tokens GROUP BY status"
            ).fetchall()
            events = connection.execute("SELECT COUNT(*) AS count FROM admin_events").fetchone()
        return {
            "ok": True,
            "tokens": {row["status"]: row["count"] for row in counts},
            "adminEvents": events["count"] if events else 0,
        }

    return app


settings = Settings.from_env()
app = create_app(settings)

__all__ = [
    "ConfigurationError",
    "Settings",
    "app",
    "calculate_remaining_gb",
    "connect_database",
    "create_app",
    "initialize_database",
    "normalize_token",
    "quota_status",
    "token_digest",
]
