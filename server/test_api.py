import asyncio
from datetime import datetime, timedelta, timezone

import httpx
import pytest

from server.api import (
    ConfigurationError,
    Settings,
    calculate_remaining_gb,
    initialize_database,
    normalize_token,
    quota_status,
    connect_database,
    create_app,
    token_digest,
    hash_password,
)


def test_normalize_token_accepts_v260_format() -> None:
    raw = " nkc-ab12-cd34-ef56-gh78-ij90-kl12 "
    assert normalize_token(raw) == "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"


def test_normalize_token_rejects_old_or_invalid_format() -> None:
    with pytest.raises(ValueError):
        normalize_token("NKC-DEMO")
    with pytest.raises(ValueError):
        normalize_token("NKC-AB12-CD34-EF56-GH78-IJ90-KL!2")


def test_remaining_quota_never_becomes_negative() -> None:
    assert calculate_remaining_gb(10, 3.25) == 6.75
    assert calculate_remaining_gb(10, 12) == 0
    with pytest.raises(ValueError):
        calculate_remaining_gb(-1, 0)


def test_quota_status_prioritizes_expiration() -> None:
    now = datetime(2030, 1, 1, tzinfo=timezone.utc)
    assert quota_status(10, 0, now - timedelta(seconds=1), now) == "expired"
    assert quota_status(10, 10, now + timedelta(days=1), now) == "quota_exhausted"
    assert quota_status(10, 2, now + timedelta(days=1), now) == "active"


def test_database_schema_is_created(tmp_path) -> None:
    database = tmp_path / "data" / "nkc.sqlite3"
    initialize_database(database)
    assert database.exists()


def test_wireguard_configuration_requires_server_values() -> None:
    settings = Settings(
        data_dir="/tmp/nkc",
        api_key="",
        server_host="",
        server_port=0,
        protocol="wireguard",
        database_path="/tmp/nkc.sqlite3",
    )
    with pytest.raises(ConfigurationError):
        settings.validate_for_wireguard()


def test_activate_returns_entitlement_and_status(tmp_path) -> None:
    database = tmp_path / "nkc.sqlite3"
    initialize_database(database)
    token = "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"
    expires = (datetime.now(timezone.utc) + timedelta(days=7)).isoformat()
    with connect_database(database) as connection:
        connection.execute(
            """INSERT INTO tokens
            (token_digest, token_fingerprint, plan_name, total_gb, used_gb,
             activated_at, expires_at, status, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (token_digest(token), token[-9:], "Hebdomadaire", 10, 2.5,
             datetime.now(timezone.utc).isoformat(), expires, "active",
             datetime.now(timezone.utc).isoformat()),
        )
    settings = Settings(
        data_dir=tmp_path,
        api_key="api-test",
        server_host="vpn.example.test",
        server_port=51820,
        protocol="wireguard",
        database_path=database,
    )
    async def run_requests():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings)),
            base_url="http://test",
        ) as client:
            response = await client.post(
                "/activate",
                json={"token": token.lower()},
                headers={"Authorization": "Bearer api-test"},
            )
            status = await client.get(
                "/status",
                params={"token": token},
                headers={"Authorization": "Bearer api-test"},
            )
            return response, status

    response, status = asyncio.run(run_requests())
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "active"
    assert body["remainingGb"] == 7.5
    assert "privateKey" not in body["wireguard"]
    assert status.status_code == 200


def test_activate_rejects_bad_key_and_unknown_token(tmp_path) -> None:
    database = tmp_path / "nkc.sqlite3"
    initialize_database(database)
    settings = Settings(
        data_dir=tmp_path,
        api_key="api-test",
        server_host="vpn.example.test",
        server_port=51820,
        protocol="wireguard",
        database_path=database,
    )
    async def run_requests():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings)),
            base_url="http://test",
        ) as client:
            missing_key = await client.post(
                "/activate", json={"token": "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"}
            )
            unknown = await client.post(
                "/activate",
                json={"token": "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"},
                headers={"Authorization": "Bearer api-test"},
            )
            invalid = await client.post(
                "/activate",
                json={"token": "NKC-DEMO"},
                headers={"Authorization": "Bearer api-test"},
            )
            return missing_key, unknown, invalid

    missing_key, unknown, invalid = asyncio.run(run_requests())
    assert missing_key.status_code == 401
    assert unknown.status_code == 404
    assert invalid.status_code == 400


def test_admin_can_activate_list_and_revoke(tmp_path) -> None:
    database = tmp_path / "nkc.sqlite3"
    initialize_database(database)
    settings = Settings(
        data_dir=tmp_path,
        api_key="",
        server_host="vpn.example.test",
        server_port=51820,
        protocol="wireguard",
        database_path=database,
        admin_user="admin",
        admin_password_hash=hash_password("mot-de-passe-test"),
        jwt_secret="test-secret-only",
    )

    async def run_requests():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings)),
            base_url="http://test",
        ) as client:
            login = await client.post(
                "/admin/login",
                json={"username": "admin", "password": "mot-de-passe-test"},
            )
            access = login.json()["access_token"]
            headers = {"Authorization": f"Bearer {access}"}
            activated = await client.post(
                "/admin/activate",
                headers=headers,
                json={
                    "token": "NKC-AB12-CD34-EF56-GH78-IJ90-KL12",
                    "planName": "Mensuel",
                    "totalGb": 30,
                    "days": 30,
                },
            )
            listed = await client.get("/admin/tokens", headers=headers)
            revoked = await client.post(
                "/admin/revoke",
                headers=headers,
                json={"token": "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"},
            )
            status = await client.get(
                "/status",
                params={"token": "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"},
            )
            return login, activated, listed, revoked, status

    login, activated, listed, revoked, status = asyncio.run(run_requests())
    assert login.status_code == 200
    assert activated.status_code == 200
    assert listed.status_code == 200
    assert len(listed.json()["items"]) == 1
    assert revoked.status_code == 200
    assert status.status_code == 410
    assert status.json()["detail"]["status"] == "revoked"
