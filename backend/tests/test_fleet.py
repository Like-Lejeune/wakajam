"""Espace flotte : inscription, véhicules, abonnement, rapport mensuel et score de conduite."""

import uuid
from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import select

from app.db.base import SessionLocal
from app.models import Annotation, Plan
from app.models.enums import AnnotationCategory, AnnotationSource, AnnotationStatus
from scripts.seed_plans import PLANS

COORDS = [[11.50, 3.87], [11.40, 3.86]]


@pytest.fixture(scope="module", autouse=True)
def plans():
    with SessionLocal() as db:
        for spec in PLANS:
            spec = {**spec, "features": [f.value for f in spec["features"]]}
            plan = db.scalar(select(Plan).where(Plan.code == spec["code"]))
            if plan is None:
                db.add(Plan(**spec))
            else:
                for k, v in spec.items():
                    setattr(plan, k, v)
        db.commit()


def _register(client, phone, name, verify=True):
    r = client.post("/auth/register", json={"phone": phone, "full_name": name, "password": "motdepasse",
                                            "accept_terms": True})
    assert r.status_code == 201, r.text
    h = {"Authorization": f"Bearer {r.json()['access_token']}"}
    if verify:  # bip reçu par la passerelle
        assert client.post("/me/phone/verify", headers=h).status_code == 201
        r = client.post("/passerelle/appels", headers={"X-Passerelle-Token": "jeton-passerelle-test"},
                        json={"caller": "+237" + phone.replace(" ", "")})
        assert r.json()["confirmed"] == 1, r.text
    return h


def _axis_with_limit(client, admin, limit=80):
    r = client.post("/axes", headers=admin, json={"code": "FLT-TEST", "name": "Axe flotte", "coordinates": COORDS})
    assert r.status_code == 201, r.text
    axis_id = r.json()["id"]
    with SessionLocal() as db:
        db.add(Annotation(axis_id=axis_id, category=AnnotationCategory.limitation_vitesse, pk_m=0, pk_end_m=20000,
                          direction="both", attributes={"limit_kmh": limit},
                          geom="SRID=4326;POINT(11.50 3.87)", source=AnnotationSource.agent,
                          status=AnnotationStatus.validee))
        db.commit()
    return axis_id


def test_inscription(client):
    h = _register(client, "699 111 001", "Gérant Test")
    me = client.get("/auth/me", headers=h).json()
    assert me["role"] == "conducteur" and me["phone"] == "699111001"
    # Même numéro (autre écriture) : refusé
    assert client.post("/auth/register", json={"phone": "+237 699 11 10 01", "full_name": "Xavier",
                                               "password": "motdepasse", "accept_terms": True}).status_code == 409
    # Rôle imposé : impossible de s'inscrire administrateur
    r = client.post("/auth/register", json={"phone": "699111009", "full_name": "Xavier", "password": "motdepasse",
                                            "accept_terms": True, "role": "admin"})
    assert r.status_code == 201
    assert client.get("/auth/me", headers={"Authorization": f"Bearer {r.json()['access_token']}"}
                      ).json()["role"] == "conducteur"


def test_devis_avec_remise(client):
    q = client.get("/plans/flotte_essentiel_mois/quote", params={"quantity": 2}).json()
    assert q == {"plan_code": "flotte_essentiel_mois", "quantity": 2, "unit_price_xaf": 3500,
                 "discount_percent": 0, "amount_xaf": 7000}
    assert client.get("/plans/flotte_essentiel_mois/quote", params={"quantity": 10}).json()["amount_xaf"] == 31500
    assert client.get("/plans/flotte_pro_mois/quote", params={"quantity": 50}).json()["amount_xaf"] == 240000
    assert client.get("/plans/premium_mois/quote", params={"quantity": 5}).json()["amount_xaf"] == 3000


def test_espace_flotte(client, admin):
    boss = _register(client, "699111101", "Patron Voyages")
    d1 = _register(client, "699111102", "Chauffeur Un")
    d2 = _register(client, "699111103", "Chauffeur Deux")
    oid = client.post("/organizations", headers=boss, json={"type": "flotte", "name": "Voyages Pilote"}).json()["id"]

    ov = client.get(f"/organizations/{oid}/overview", headers=boss).json()
    assert ov["subscription"] is None and ov["paid_vehicles"] == 0 and ov["role"] == "proprietaire"
    assert client.get(f"/organizations/{oid}/report", headers=boss, params={"month": "2027-01"}).status_code == 402
    assert client.get(f"/organizations/{oid}/overview", headers=d1).status_code == 403

    pay = client.post("/billing/checkout", headers=boss, json={
        "plan_code": "flotte_essentiel_mois", "provider": "simulation", "phone": "699000001",
        "organization_id": oid, "quantity": 2}).json()
    assert pay["amount_xaf"] == 7000
    assert client.get(f"/billing/payments/{pay['id']}", headers=boss).json()["status"] == "reussi"

    v1 = client.post(f"/organizations/{oid}/vehicles", headers=boss,
                     json={"plate": "ce 001 aa", "label": "Bus 1", "driver_phone": "699111102"}).json()
    v2 = client.post(f"/organizations/{oid}/vehicles", headers=boss, json={"plate": "CE 002 AA"}).json()
    assert v1["plate"] == "CE 001 AA"
    ov = client.get(f"/organizations/{oid}/overview", headers=boss).json()
    assert ov["subscription"]["plan_code"] == "flotte_essentiel_mois" and ov["paid_vehicles"] == 2
    assert ov["active_vehicles"] == 2 and ov["drivers"] == 1

    # Modifier : chauffeur, libellé ; retirer un véhicule libère une place
    r = client.patch(f"/organizations/{oid}/vehicles/{v2['id']}", headers=boss,
                     json={"driver_phone": "699111103", "label": "Bus 2"})
    assert r.status_code == 200 and r.json()["label"] == "Bus 2"
    assert client.patch(f"/organizations/{oid}/vehicles/{v2['id']}", headers=boss, json={"is_active": False}
                        ).json()["is_active"] is False
    v3 = client.post(f"/organizations/{oid}/vehicles", headers=boss, json={"plate": "CE 003 AA"})
    assert v3.status_code == 201
    # Réactiver le véhicule 2 dépasserait l'abonnement
    assert client.patch(f"/organizations/{oid}/vehicles/{v2['id']}", headers=boss, json={"is_active": True}
                        ).status_code == 402
    assert client.delete(f"/organizations/{oid}/vehicles/{v3.json()['id']}", headers=boss).status_code == 204
    assert client.patch(f"/organizations/{oid}/vehicles/{v2['id']}", headers=boss, json={"is_active": True}
                        ).status_code == 200
    assert client.delete(f"/organizations/{oid}/vehicles/999999", headers=boss).status_code == 404

    # Trajets : le chauffeur 1 accepte le partage de son score, le chauffeur 2 non
    axis_id = _axis_with_limit(client, admin)
    assert client.put("/me/consents", headers=d1, json={"telemetry": True, "score_sharing": True}).status_code == 200
    assert client.put("/me/consents", headers=d2, json={"telemetry": True}).status_code == 200
    t0 = datetime(2027, 1, 12, 7, 0, tzinfo=timezone.utc)

    def drive(headers, speeds, brake_at=None):
        trip_id = str(uuid.uuid4())
        pts = []
        lon = 11.499
        for i, sp in enumerate(speeds):
            lon -= sp / 3.6 / 111000  # avance à la vitesse indiquée
            p = {"t": (t0 + timedelta(seconds=i)).isoformat(), "lon": round(lon, 7), "lat": 3.8699,
                 "speed_kmh": sp, "accuracy_m": 5}
            if brake_at is not None and i == brake_at:
                p["decel_min"] = -4.5
            pts.append(p)
        r = client.post("/telemetry/batch", headers=headers, json={
            "trip": {"id": trip_id, "axis_id": axis_id, "direction": "forward", "started_at": t0.isoformat(),
                     "ended_at": (t0 + timedelta(seconds=len(speeds))).isoformat()},
            "points": pts})
        assert r.status_code == 200, r.text

    # 30 s à 100 km/h (limite 80 + tolérance 8), puis 120 s à 72 ; un freinage brusque
    drive(d1, [100] * 30 + [72] * 120, brake_at=40)
    drive(d2, [110] * 150)

    rep = client.get(f"/organizations/{oid}/report", headers=boss, params={"month": "2027-01"}).json()
    rows = {r["phone"]: r for r in rep["drivers"]}
    one, two = rows["699111102"], rows["699111103"]
    assert one["shared"] is True and one["vehicles"] == ["CE 001 AA"]
    assert one["trips"] == 1 and 2.5 < one["distance_km"] < 3.6
    assert one["speeding_episodes"] == 1 and one["harsh_brakes"] == 1
    assert 15 < one["over_speed_pct"] < 25
    assert one["score"] is not None and 50 < one["score"] < 85, one["score"]
    # Sans accord, aucun chiffre ; et ses excès ne comptent pas dans les tronçons signalés
    assert two["shared"] is False and two["score"] is None and two["trips"] is None
    assert rep["total_trips"] == 1 and rep["fleet_score"] == one["score"]
    assert rep["spots"] and rep["spots"][0]["axis_name"] == "Axe flotte" and rep["spots"][0]["drivers"] == 1

    # Autre mois : rien ; mois mal écrit : refusé
    empty = client.get(f"/organizations/{oid}/report", headers=boss, params={"month": "2027-02"}).json()
    assert empty["total_trips"] == 0 and empty["fleet_score"] is None
    assert client.get(f"/organizations/{oid}/report", headers=boss, params={"month": "janvier"}).status_code == 422
    # Un chauffeur ne voit pas le rapport de la flotte
    assert client.get(f"/organizations/{oid}/report", headers=d1, params={"month": "2027-01"}).status_code == 403

