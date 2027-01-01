"""Mon compte : nom, départ d'une flotte, suppression du compte, moyens de paiement ouverts."""

import uuid
from datetime import datetime, timezone

from sqlalchemy import func, select

from app.db.base import SessionLocal
from app.models import Organization, OrganizationMember, TrackPoint, Trip, User

GW = {"X-Passerelle-Token": "jeton-passerelle-test"}


def _reg(client, phone, name="Awa Bello", verify=False):
    r = client.post("/auth/register", json={"phone": phone, "full_name": name, "password": "motdepasse",
                                            "accept_terms": True})
    assert r.status_code == 201, r.text
    h = {"Authorization": f"Bearer {r.json()['access_token']}"}
    if verify:
        client.post("/me/phone/verify", headers=h)
        client.post("/passerelle/appels", headers=GW, json={"caller": phone})
    return h


def test_changer_son_nom(client):
    h = _reg(client, "656000001")
    assert client.patch("/me", headers=h, json={"full_name": "  Awa  Ngo Bello "}).json()["full_name"] == "Awa Ngo Bello"
    assert client.patch("/me", headers=h, json={"full_name": "   "}).status_code == 422


def test_quitter_une_flotte(client):
    boss, drv = _reg(client, "656000002"), _reg(client, "656000003", verify=True)
    oid = client.post("/organizations", headers=boss, json={"type": "flotte", "name": "Trans A"}).json()["id"]
    client.post(f"/organizations/{oid}/members", headers=boss, json={"phone": "656000003", "role": "chauffeur"})
    boss_id = client.get("/auth/me", headers=boss).json()["id"]
    drv_id = client.get("/auth/me", headers=drv).json()["id"]
    assert client.delete(f"/organizations/{oid}/members/{boss_id}", headers=drv).status_code == 403
    assert client.delete(f"/organizations/{oid}/members/{drv_id}", headers=drv).status_code == 204
    assert client.get("/organizations/mine", headers=drv).json() == []


def test_supprimer_son_compte(client, admin):
    axis = client.post("/axes", headers=admin, json={"code": "SUPPR", "name": "Axe suppression",
                                                     "coordinates": [[11.0, 4.0], [11.1, 4.0]]}).json()["id"]
    h = _reg(client, "656000004", verify=True)
    uid = uuid.UUID(client.get("/auth/me", headers=h).json()["id"])
    client.put("/me/consents", headers=h, json={"telemetry": True, "score_sharing": True})
    now = datetime.now(timezone.utc).isoformat()
    tid = str(uuid.uuid4())
    r = client.post("/telemetry/batch", headers=h, json={
        "trip": {"id": tid, "axis_id": axis, "direction": "forward", "started_at": now, "ended_at": None},
        "points": [{"t": now, "lon": 11.01, "lat": 4.0, "speed_kmh": 80, "accuracy_m": 5}]})
    assert r.status_code == 200, r.text
    rep = client.post("/reports", headers=h, json={"client_id": str(uuid.uuid4()), "axis_id": axis,
                                                   "category": "nid_de_poule", "lon": 11.02, "lat": 4.0,
                                                   "observed_at": now})
    assert rep.status_code == 201, rep.text
    oid = client.post("/organizations", headers=h, json={"type": "flotte", "name": "Seul à bord"}).json()["id"]

    assert client.post("/me/delete", headers=h, json={"password": "faux"}).status_code == 403
    assert client.post("/me/delete", headers=h, json={"password": "motdepasse"}).status_code == 204
    assert client.get("/auth/me", headers=h).status_code == 401
    assert client.post("/auth/login", json={"phone": "656000004", "password": "motdepasse"}).status_code == 401
    with SessionLocal() as db:
        u = db.get(User, uid)
        assert u.full_name is None and u.phone.startswith("suppr-") and not u.is_active
        assert db.get(Trip, uuid.UUID(tid)) is None
        assert db.scalar(select(func.count()).select_from(TrackPoint).where(TrackPoint.trip_id == uuid.UUID(tid))) == 0
        assert db.get(Organization, uuid.UUID(oid)).is_active is False
    # Le signalement reste utile aux autres
    assert any(r["id"] == rep.json()["id"] for r in client.get(f"/axes/{axis}/reports", headers=admin).json())
    # Le numéro peut resservir
    assert client.get("/auth/me", headers=_reg(client, "656000004")).json()["phone_verified_at"] is None


def test_la_flotte_passe_au_gestionnaire(client):
    boss, second = _reg(client, "656000005"), _reg(client, "656000006", verify=True)
    oid = client.post("/organizations", headers=boss, json={"type": "flotte", "name": "Trans B"}).json()["id"]
    client.post(f"/organizations/{oid}/members", headers=boss, json={"phone": "656000006", "role": "gestionnaire"})
    assert client.post("/me/delete", headers=boss, json={"password": "motdepasse"}).status_code == 204
    mine = client.get("/organizations/mine", headers=second).json()
    assert mine[0]["role"] == "proprietaire" and mine[0]["is_active"]
    with SessionLocal() as db:
        assert db.scalar(select(func.count()).select_from(OrganizationMember).where(
            OrganizationMember.organization_id == uuid.UUID(oid))) == 1


def test_equipe_non_supprimable_et_paiements_ouverts(client, admin):
    assert client.post("/me/delete", headers=admin, json={"password": "motdepasse"}).status_code == 403
    assert client.get("/billing/providers").json() == ["simulation"]  # ni MoMo ni Orange configurés ici
