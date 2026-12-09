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


WG_SERVER_KEY = __import__("base64").b64encode(bytes(range(1, 33))).decode()
WG_CLIENT_KEY = __import__("base64").b64encode(bytes(range(33, 65))).decode()
WG_OTHER_KEY = __import__("base64").b64encode(bytes(range(65, 97))).decode()
WG_TOKEN = "NKC-AB12-CD34-EF56-GH78-IJ90-KL12"


class FakeWireGuardRunner:
    def __init__(self, existing=None, fail_on=None):
        self.peers = dict(existing or {})
        self.calls = []
        self.fail_on = fail_on

    def __call__(self, args, **kwargs):
        self.calls.append((list(args), kwargs))
        operation = args[1]
        if self.fail_on == operation:
            return type("Result", (), {
                "returncode": 1,
                "stdout": "",
                "stderr": "private-key-secret must never escape",
            })()
        if operation == "show":
            output = "".join(f"{key}\t{address}\n" for key, address in self.peers.items())
            return type("Result", (), {"returncode": 0, "stdout": output, "stderr": ""})()
        if operation == "set" and args[-1] == "remove":
            self.peers.pop(args[4], None)
        elif operation == "set":
            self.peers[args[4]] = args[6]
        return type("Result", (), {"returncode": 0, "stdout": "", "stderr": ""})()


def _wireguard_settings(tmp_path, *, api_key="api-test", admin=False):
    values = dict(
        data_dir=tmp_path,
        api_key=api_key,
        server_host="vpn.example.test",
        server_port=51820,
        protocol="wireguard",
        database_path=tmp_path / "nkc.sqlite3",
        wireguard_interface="wg0",
        wireguard_network="10.8.0.0/24",
        wireguard_server_address="10.8.0.1",
        wireguard_server_public_key=WG_SERVER_KEY,
    )
    if admin:
        values.update(
            admin_user="admin",
            admin_password_hash=hash_password("mot-de-passe-test"),
            jwt_secret="test-secret-only",
        )
    return Settings(**values)


def _seed_wireguard_token(database, token=WG_TOKEN, *, expires=None, status="active"):
    initialize_database(database)
    expiry = expires or (datetime.now(timezone.utc) + timedelta(days=7)).isoformat()
    now = datetime.now(timezone.utc).isoformat()
    with connect_database(database) as connection:
        connection.execute(
            """INSERT INTO tokens
            (token_digest, token_fingerprint, plan_name, total_gb, used_gb,
             activated_at, expires_at, status, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (token_digest(token), token[-9:], "Mensuel", 30, 0, now, expiry, status, now),
        )


def _post(client, url, *, json, auth="Bearer api-test"):
    headers = {"Authorization": auth} if auth is not None else {}
    return client.post(url, json=json, headers=headers)


def test_wireguard_provisioning_idempotence_conflict_and_address_reservations(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner(existing={WG_OTHER_KEY: "10.8.0.2/32, 10.8.0.3/32, 10.8.0.4/32"})
    settings = _wireguard_settings(tmp_path)

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings, wg_runner=runner)),
            base_url="http://test",
        ) as client:
            first = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            calls_after_first = len(runner.calls)
            repeated = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            different_key = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_OTHER_KEY})
            return first, repeated, different_key, calls_after_first

    first, repeated, different_key, calls_after_first = asyncio.run(run())
    assert first.status_code == 201
    config = first.json()["wireguard"]
    assert config == {
        "protocol": "wireguard",
        "serverHost": "vpn.example.test",
        "serverPort": 51820,
        "serverPublicKey": WG_SERVER_KEY,
        "dns": ["1.1.1.1", "8.8.8.8"],
        "mtu": 1280,
        "allowedIps": ["0.0.0.0/0"],
        "persistentKeepalive": 25,
        "clientAddress": "10.8.0.5/32",
    }
    assert "privateKey" not in config
    assert repeated.status_code == 200
    assert repeated.json() == first.json()
    assert len(runner.calls) == calls_after_first
    assert different_key.status_code == 409
    assert all("private-key-secret" not in response.text for response in (first, repeated, different_key))
    with connect_database(database) as connection:
        rows = connection.execute("SELECT token_digest, public_key, client_address FROM wireguard_peers").fetchall()
    assert len(rows) == 1
    assert rows[0]["public_key"] == WG_CLIENT_KEY
    assert rows[0]["client_address"] == "10.8.0.5/32"


def test_wireguard_requires_auth_and_active_entitlement_before_system_calls(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    expired = (datetime.now(timezone.utc) - timedelta(seconds=1)).isoformat()
    _seed_wireguard_token(database, expires=expired)
    runner = FakeWireGuardRunner()
    settings = _wireguard_settings(tmp_path)

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings, wg_runner=runner)),
            base_url="http://test",
        ) as client:
            no_auth = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY}, auth=None)
            expired_response = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            bad_key = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": "bad"})
            return no_auth, expired_response, bad_key

    no_auth, expired_response, bad_key = asyncio.run(run())
    assert no_auth.status_code == 401
    assert expired_response.status_code == 410
    assert bad_key.status_code == 400
    assert runner.calls == []


def test_wireguard_rejects_public_key_already_on_interface_without_mutating_peer(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner(existing={WG_CLIENT_KEY: "10.8.0.9/32"})

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(_wireguard_settings(tmp_path), wg_runner=runner)),
            base_url="http://test",
        ) as client:
            return await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})

    response = asyncio.run(run())
    assert response.status_code == 409
    assert runner.peers == {WG_CLIENT_KEY: "10.8.0.9/32"}
    assert [call[0][1] for call in runner.calls] == ["show"]


def test_wireguard_runner_failure_is_sanitized_and_does_not_reserve_ip(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner(fail_on="set")

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(_wireguard_settings(tmp_path), wg_runner=runner)),
            base_url="http://test",
        ) as client:
            return await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})

    response = asyncio.run(run())
    assert response.status_code == 503
    assert "private-key-secret" not in response.text
    with connect_database(database) as connection:
        assert connection.execute("SELECT COUNT(*) FROM wireguard_peers").fetchone()[0] == 0


def test_wireguard_delete_is_idempotent_even_after_expiration(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner()
    settings = _wireguard_settings(tmp_path)

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings, wg_runner=runner)),
            base_url="http://test",
        ) as client:
            created = await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            with connect_database(database) as connection:
                connection.execute(
                    "UPDATE tokens SET expires_at=? WHERE token_digest=?",
                    ((datetime.now(timezone.utc) - timedelta(days=1)).isoformat(), token_digest(WG_TOKEN)),
                )
            deleted = await client.request("DELETE", "/wireguard/peers", json={"token": WG_TOKEN}, headers={"Authorization": "Bearer api-test"})
            calls_after_delete = len(runner.calls)
            repeated = await client.request("DELETE", "/wireguard/peers", json={"token": WG_TOKEN}, headers={"Authorization": "Bearer api-test"})
            return created, deleted, repeated, calls_after_delete

    created, deleted, repeated, calls_after_delete = asyncio.run(run())
    assert created.status_code == 201
    assert deleted.status_code == 200 and deleted.json() == {"ok": True, "removed": True}
    assert repeated.status_code == 200 and repeated.json() == {"ok": True, "removed": False}
    assert len(runner.calls) == calls_after_delete
    assert runner.peers == {}
    with connect_database(database) as connection:
        assert connection.execute("SELECT COUNT(*) FROM wireguard_peers").fetchone()[0] == 0


def test_admin_revoke_removes_linked_peer_and_can_retry(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner()
    settings = _wireguard_settings(tmp_path, api_key="", admin=True)

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings, wg_runner=runner)),
            base_url="http://test",
        ) as client:
            login = await client.post("/admin/login", json={"username": "admin", "password": "mot-de-passe-test"})
            headers = {"Authorization": f"Bearer {login.json()['access_token']}"}
            created = await client.post("/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            revoked = await client.post("/admin/revoke", json={"token": WG_TOKEN}, headers=headers)
            again = await client.post("/admin/revoke", json={"token": WG_TOKEN}, headers=headers)
            return created, revoked, again

    created, revoked, again = asyncio.run(run())
    assert created.status_code == 201
    assert revoked.status_code == 200 and revoked.json()["status"] == "revoked"
    assert again.status_code == 200
    assert runner.peers == {}
    with connect_database(database) as connection:
        assert connection.execute("SELECT COUNT(*) FROM wireguard_peers").fetchone()[0] == 0
        assert connection.execute("SELECT status FROM tokens").fetchone()[0] == "revoked"


def test_wireguard_removal_failure_keeps_binding_for_retry(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner()
    settings = _wireguard_settings(tmp_path)

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(settings, wg_runner=runner)),
            base_url="http://test",
        ) as client:
            await _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
            runner.fail_on = "set"
            failed = await client.request("DELETE", "/wireguard/peers", json={"token": WG_TOKEN}, headers={"Authorization": "Bearer api-test"})
            runner.fail_on = None
            retried = await client.request("DELETE", "/wireguard/peers", json={"token": WG_TOKEN}, headers={"Authorization": "Bearer api-test"})
            return failed, retried

    failed, retried = asyncio.run(run())
    assert failed.status_code == 503
    assert "private-key-secret" not in failed.text
    assert retried.status_code == 200 and retried.json()["removed"] is True



def test_concurrent_provisioning_creates_one_binding_across_workers(tmp_path):
    database = tmp_path / "nkc.sqlite3"
    _seed_wireguard_token(database)
    runner = FakeWireGuardRunner()

    async def run():
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=create_app(_wireguard_settings(tmp_path), wg_runner=runner)),
            base_url="http://test",
        ) as client:
            requests = [
                _post(client, "/wireguard/peers", json={"token": WG_TOKEN, "publicKey": WG_CLIENT_KEY})
                for _ in range(2)
            ]
            return await asyncio.gather(*requests)

    first, second = asyncio.run(run())
    assert sorted((first.status_code, second.status_code)) == [200, 201]
    assert first.json() == second.json()
    assert sum(call[0][1] == "set" for call in runner.calls) == 1
    with connect_database(database) as connection:
        assert connection.execute("SELECT COUNT(*) FROM wireguard_peers").fetchone()[0] == 1
