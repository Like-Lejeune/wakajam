"""Les tests tournent contre une vraie base PostGIS (TEST_DATABASE_URL).

Exemple : TEST_DATABASE_URL=postgresql+psycopg://route:route@localhost:5432/route_test pytest
La base est vidée et recréée via les migrations Alembic.
"""

import os

import pytest

TEST_URL = os.environ.get("TEST_DATABASE_URL")
if not TEST_URL:
    pytest.skip("TEST_DATABASE_URL non défini", allow_module_level=True)
os.environ["DATABASE_URL"] = TEST_URL
os.environ.setdefault("JWT_SECRET", "test-secret-not-for-production-0123456789")
os.environ["PAYMENTS_SIMULATION"] = "true"
os.environ["BIP_SIMULATION"] = "true"  # confirmer un bip sans appel
os.environ["BIP_GATEWAY_TOKEN"] = "jeton-passerelle-test"
import tempfile  # noqa: E402

os.environ["MEDIA_DIR"] = tempfile.mkdtemp(prefix="route-media-")

from datetime import datetime, timezone  # noqa: E402

from alembic import command  # noqa: E402
from alembic.config import Config  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.core.security import hash_password  # noqa: E402
from app.db.base import SessionLocal, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.models import User, VoicePreference  # noqa: E402
from app.models.enums import Role  # noqa: E402

HERE = os.path.dirname(os.path.dirname(__file__))


@pytest.fixture(scope="session", autouse=True)
def database():
    with engine.begin() as conn:
        conn.execute(text("DROP SCHEMA public CASCADE; CREATE SCHEMA public;"))
    cfg = Config(os.path.join(HERE, "alembic.ini"))
    cfg.set_main_option("script_location", os.path.join(HERE, "alembic"))
    command.upgrade(cfg, "head")
    with SessionLocal() as db:
        for phone, role in [("600000001", Role.admin), ("600000002", Role.superviseur),
                            ("600000003", Role.agent), ("600000004", Role.agent)]:
            u = User(phone=phone, full_name=role.value, role=role, password_hash=hash_password("motdepasse"),
                     consent_telemetry_at=datetime.now(timezone.utc), phone_verified_at=datetime.now(timezone.utc))
            u.voice_preference = VoicePreference(enabled_categories=[])
            db.add(u)
        db.commit()
    yield


@pytest.fixture(scope="session")
def client():
    return TestClient(app)


def _token(client, phone):
    r = client.post("/auth/login", json={"phone": phone, "password": "motdepasse"})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


@pytest.fixture(scope="session")
def admin(client):
    return _token(client, "600000001")


@pytest.fixture(scope="session")
def superviseur(client):
    return _token(client, "600000002")


@pytest.fixture(scope="session")
def agent(client):
    return _token(client, "600000003")


@pytest.fixture(scope="session")
def agent2(client):
    return _token(client, "600000004")
