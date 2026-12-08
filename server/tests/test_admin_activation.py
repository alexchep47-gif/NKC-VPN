import os
import tempfile

from fastapi.testclient import TestClient

os.environ["NKC_DATA_DIR"] = tempfile.mkdtemp(prefix="nkc-api-tests-")
os.environ["NKC_ADMIN_API_KEY"] = "ci-admin-key-0123456789-0123456789"
os.environ["NKC_JWT_SECRET"] = "ci-jwt-secret-0123456789-0123456789"

from server import api


ADMIN_KEY = os.environ["NKC_ADMIN_API_KEY"]
TOKEN = "NKC-TEST-0001"
ACTIVATION = {
    "token": TOKEN,
    "plan_name": "HEBDOMADAIRE 5 GO",
    "quota_go": 5,
    "days": 7,
    "bandwidth_mbps": 10,
}


def make_client(tmp_path, monkeypatch):
    monkeypatch.setattr(api, "DATA_DIR", tmp_path)
    monkeypatch.setattr(api, "DB_PATH", tmp_path / "test.sqlite3")
    monkeypatch.setattr(api, "ADMIN_API_KEY", ADMIN_KEY)
    api.init_db()
    return TestClient(api.app)


def test_activation_rejects_missing_or_invalid_admin_key(tmp_path, monkeypatch):
    client = make_client(tmp_path, monkeypatch)
    try:
        assert client.post("/admin/activate", json=ACTIVATION).status_code == 401
        response = client.post(
            "/admin/activate",
            headers={"X-NKC-Admin-Key": "incorrect-key"},
            json=ACTIVATION,
        )
        assert response.status_code == 401
    finally:
        client.close()


def test_activation_syncs_plan_and_registers_wireguard_peer(tmp_path, monkeypatch):
    client = make_client(tmp_path, monkeypatch)
    peers = []
    monkeypatch.setattr(api, "wg_set_peer", lambda public_key, ip: peers.append((public_key, ip)))
    public_key = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

    try:
        activation = client.post(
            "/admin/activate",
            headers={"X-NKC-Admin-Key": ADMIN_KEY},
            json=ACTIVATION,
        )
        assert activation.status_code == 200
        assert activation.json()["ok"] is True
        assert activation.json()["plan_name"] == ACTIVATION["plan_name"]
        assert activation.json()["activated_at"]

        status_before_registration = client.get("/status", params={"token": TOKEN})
        assert status_before_registration.status_code == 200
        assert status_before_registration.json()["active"] is True
        assert status_before_registration.json()["plan"]["quota_go"] == 5

        registration = client.post(
            "/register",
            json={"token": TOKEN, "publicKey": public_key},
        )
        assert registration.status_code == 200
        assert registration.json()["updated"] is True
        assert len(peers) == 1
        assert peers[0][0] == public_key
        assert peers[0][1]

        status_after_registration = client.get("/status", params={"token": TOKEN})
        assert status_after_registration.status_code == 200
        assert status_after_registration.json()["active"] is True
        assert status_after_registration.json()["plan"]["name"] == ACTIVATION["plan_name"]
    finally:
        client.close()
