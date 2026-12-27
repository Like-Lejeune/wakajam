"""Monétisation : offres, paiement mobile money, droits, flottes, consentements."""

import uuid
from datetime import datetime, timedelta, timezone

import httpx
import pytest

from app.core.config import settings
from app.db.base import SessionLocal
from app.models import Plan
from app.services import payments
from scripts.seed_plans import PLANS


@pytest.fixture(scope="module", autouse=True)
def plans():
    with SessionLocal() as db:
        if db.query(Plan).count() == 0:
            for spec in PLANS:
                db.add(Plan(**{**spec, "features": [f.value for f in spec["features"]]}))
            db.commit()


def _features(client, headers):
    return set(client.get("/me/entitlements", headers=headers).json()["features"])


def _pay(client, headers, **body):
    r = client.post("/billing/checkout", headers=headers, json={"provider": "simulation", "phone": "699000001", **body})
    assert r.status_code == 201, r.text
    return client.get(f"/billing/payments/{r.json()['id']}", headers=headers).json()


def test_offres_publiques(client):
    codes = [p["code"] for p in client.get("/plans").json()]  # sans connexion
    assert "premium_mois" in codes and "flotte_essentiel_mois" in codes and "flotte_pro_mois" in codes
    assert "flotte_mois" not in codes  # ancienne offre retirée
    assert "api_donnees_mois" not in codes  # offres sur devis non affichées


def test_premium_particulier(client, agent2):
    free = _features(client, agent2)
    assert free == {"alertes_securite", "signalements", "hors_ligne_un_axe"}

    # Paiement refusé (numéro simulé qui finit par 0) : aucun droit
    failed = _pay(client, agent2, plan_code="premium_mois", phone="699000010")
    assert failed["status"] == "echoue" and failed["failure_reason"]
    assert _features(client, agent2) == free

    ok = _pay(client, agent2, plan_code="premium_mois")
    assert ok["status"] == "reussi" and ok["amount_xaf"] == 3000
    feats = _features(client, agent2)
    assert {"musique", "detection_fatigue", "hors_ligne_tous_axes"} <= feats
    assert "alertes_securite" in feats and "tableau_de_bord_flotte" not in feats

    # Un deuxième achat prolonge au lieu de doubler
    again = _pay(client, agent2, plan_code="premium_mois")
    first_end = datetime.fromisoformat(ok["subscription_ends_at"])
    second_end = datetime.fromisoformat(again["subscription_ends_at"])
    assert abs((second_end - first_end) - timedelta(days=30)) < timedelta(seconds=5)

    # Une offre personnelle ne s'achète pas pour une organisation
    r = client.post("/billing/checkout", headers=agent2, json={
        "plan_code": "premium_mois", "provider": "simulation", "phone": "699000001",
        "organization_id": str(uuid.uuid4())})
    assert r.status_code == 422


def test_flotte(client, agent, agent2, superviseur):
    org = client.post("/organizations", headers=agent, json={"type": "flotte", "name": "Voyages Test"}).json()
    oid = org["id"]
    assert client.get("/organizations/mine", headers=agent).json()[0]["role"] == "proprietaire"

    # Sans abonnement, pas de véhicule
    assert client.post(f"/organizations/{oid}/vehicles", headers=agent, json={"plate": "CE 123 AB"}).status_code == 402

    # Seul un gestionnaire peut payer pour l'organisation
    r = client.post("/billing/checkout", headers=superviseur, json={
        "plan_code": "flotte_essentiel_mois", "provider": "simulation", "phone": "699000001", "organization_id": oid, "quantity": 2})
    assert r.status_code == 403

    pay = _pay(client, agent, plan_code="flotte_essentiel_mois", organization_id=oid, quantity=2)
    assert pay["status"] == "reussi" and pay["amount_xaf"] == 7000

    assert client.post(f"/organizations/{oid}/vehicles", headers=agent,
                       json={"plate": "ce 123 ab", "driver_phone": "600000004"}).json()["plate"] == "CE 123 AB"
    assert client.post(f"/organizations/{oid}/vehicles", headers=agent, json={"plate": "LT 456 CD"}).status_code == 201
    assert client.post(f"/organizations/{oid}/vehicles", headers=agent, json={"plate": "OU 789 EF"}).status_code == 402

    # Le chauffeur rattaché au véhicule reçoit le premium, pas le tableau de bord
    members = {m["phone"]: m["role"] for m in client.get(f"/organizations/{oid}/members", headers=agent).json()}
    assert members["600000004"] == "chauffeur"
    driver = _features(client, agent2)
    assert "musique" in driver and "tableau_de_bord_flotte" not in driver
    assert "tableau_de_bord_flotte" in _features(client, agent)

    # Un chauffeur ne gère pas la flotte
    assert client.get(f"/organizations/{oid}/members", headers=agent2).status_code == 403


def test_mtn_momo(client, agent, monkeypatch):
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        if request.url.path == "/collection/token/":
            return httpx.Response(200, json={"access_token": "jeton", "expires_in": 3600})
        if request.method == "POST" and request.url.path == "/collection/v1_0/requesttopay":
            return httpx.Response(202)
        if request.method == "GET" and request.url.path.startswith("/collection/v1_0/requesttopay/"):
            return httpx.Response(200, json={"status": "SUCCESSFUL", "amount": "200", "currency": "XAF"})
        return httpx.Response(404)

    monkeypatch.setattr(settings, "momo_subscription_key", "cle")
    monkeypatch.setattr(settings, "momo_api_user", "utilisateur")
    monkeypatch.setattr(settings, "momo_api_key", "secret")
    provider = payments.MtnMomoProvider(
        client=httpx.Client(transport=httpx.MockTransport(handler), base_url="https://momo.test"))
    payments.override_provider("mtn_momo", provider)
    try:
        r = client.post("/billing/checkout", headers=agent, json={
            "plan_code": "pass_voyage", "provider": "mtn_momo", "phone": "699 12 34 56"})
        assert r.status_code == 201, r.text
        assert r.json()["status"] == "en_attente" and "126" in r.json()["instructions"]

        req = next(c for c in calls if c.url.path == "/collection/v1_0/requesttopay")
        body = req.read().decode()
        assert '"partyId":"237699123456"' in body.replace(" ", "") and '"amount":"200"' in body.replace(" ", "")
        assert req.headers["X-Target-Environment"] == settings.momo_target_environment
        ref = req.headers["X-Reference-Id"]

        # Le rappel ne sert qu'à retrouver le paiement : le statut est relu chez MTN
        assert client.post("/billing/callback/mtn_momo", json={"referenceId": ref, "status": "FAILED"}).status_code == 204
        status = client.get(f"/billing/payments/{r.json()['id']}", headers=agent).json()
        assert status["status"] == "reussi"
    finally:
        payments.override_provider("mtn_momo", None)


def test_consentement_traces(client, admin):
    # Un nouveau compte sans consentement : ses traces sont refusées
    client.post("/users", headers=admin, json={"phone": "600000077", "role": "conducteur", "password": "motdepasse77"})
    tok = client.post("/auth/login", json={"phone": "600000077", "password": "motdepasse77"}).json()["access_token"]
    h = {"Authorization": f"Bearer {tok}"}
    axis_id = client.post("/axes", headers=admin, json={
        "code": "CONSENT-TEST", "name": "Test consentement", "coordinates": [[11.50, 3.87], [11.40, 3.86]]}).json()["id"]
    t0 = datetime.now(timezone.utc).isoformat()
    body = {"trip": {"id": str(uuid.uuid4()), "axis_id": axis_id, "direction": "forward", "started_at": t0},
            "points": [{"t": t0, "lon": 11.5, "lat": 3.87}]}
    assert client.get("/me/consents", headers=h).json()["telemetry"] is False
    assert client.post("/telemetry/batch", headers=h, json=body).status_code == 451

    c = client.put("/me/consents", headers=h, json={"telemetry": True}).json()
    assert c["telemetry"] is True and c["telemetry_at"]
    assert client.post("/telemetry/batch", headers=h, json=body).status_code == 200

    # Retrait du consentement
    client.put("/me/consents", headers=h, json={"telemetry": False})
    assert client.post("/telemetry/batch", headers=h, json=body).status_code == 451
