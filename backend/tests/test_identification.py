"""Identification : inscription libre, numéro vérifié par bip ou par paiement mobile money,
vérification exigée pour rejoindre une flotte, mot de passe oublié par bip."""

import pytest
from sqlalchemy import select

from app.core.phone import InvalidPhone, normalize_phone
from app.db.base import SessionLocal
from app.models import Plan
from scripts.seed_plans import PLANS

GW = {"X-Passerelle-Token": "jeton-passerelle-test"}


@pytest.fixture(scope="module", autouse=True)
def plans():
    with SessionLocal() as db:
        for spec in PLANS:
            if db.scalar(select(Plan).where(Plan.code == spec["code"])) is None:
                db.add(Plan(**{**spec, "features": [f.value for f in spec["features"]]}))
        db.commit()


@pytest.mark.parametrize("raw,expected", [
    ("677 12 34 56", "677123456"), ("+237 677-12-34-56", "677123456"), ("00237677123456", "677123456"),
    ("237677123456", "677123456"), ("222 23 45 67", "222234567"), ("+1 514 555 0199", "+15145550199"),
])
def test_normalisation(raw, expected):
    assert normalize_phone(raw) == expected


@pytest.mark.parametrize("raw", ["12345", "77712345", "+237 77 12 34", "abc"])
def test_numero_invalide(raw):
    with pytest.raises(InvalidPhone):
        normalize_phone(raw)


def _reg(client, phone, **extra):
    r = client.post("/auth/register", json={"phone": phone, "full_name": "  Awa   Bello ", "password": "motdepasse",
                                            "accept_terms": True, **extra})
    return r


def _h(r):
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def test_inscription_libre(client):
    assert _reg(client, "655001122", accept_terms=False).status_code == 422
    r = _reg(client, "+237 655 00 11 22")
    assert r.status_code == 201, r.text
    me = client.get("/auth/me", headers=_h(r)).json()
    assert me["phone"] == "655001122" and me["full_name"] == "Awa Bello" and me["phone_verified_at"] is None
    assert client.post("/auth/login", json={"phone": "655 00 11 22", "password": "motdepasse"}).status_code == 200


def test_verification_par_bip(client):
    h = _h(_reg(client, "655001133"))
    start = client.post("/me/phone/verify", headers=h).json()
    assert start["phone"] == "655001133" and start["secret"]
    st = lambda: client.get(f"/auth/bip/{start['check_id']}", params={"secret": start["secret"]}).json()["state"]
    assert st() == "en_attente"
    # Mauvais secret : rien
    assert client.get(f"/auth/bip/{start['check_id']}", params={"secret": "x"}).status_code == 404
    # Passerelle : jeton obligatoire ; un autre numéro ne confirme rien
    assert client.post("/passerelle/appels", json={"caller": "655001133"}).status_code == 401
    assert client.post("/passerelle/appels", headers=GW, json={"caller": "655009988"}).json()["confirmed"] == 0
    assert client.post("/passerelle/appels", headers=GW, json={"caller": "numéro masqué"}).json()["confirmed"] == 0
    assert client.post("/passerelle/appels", headers=GW, json={"caller": "+237655001133"}).json()["confirmed"] == 1
    assert st() == "utilisee"
    assert client.get("/auth/me", headers=h).json()["phone_verified_at"]
    assert client.post("/me/phone/verify", headers=h).status_code == 409


def test_flotte_exige_un_numero_verifie(client):
    boss = _h(_reg(client, "655001144"))
    oid = client.post("/organizations", headers=boss, json={"type": "flotte", "name": "Voyages Bip"}).json()["id"]
    _reg(client, "655001145")
    r = client.post(f"/organizations/{oid}/members", headers=boss, json={"phone": "655001145", "role": "chauffeur"})
    assert r.status_code == 409 and "vérifier son numéro" in r.json()["detail"]


def test_paiement_momo_verifie_le_numero(client):
    h = _h(_reg(client, "655001155"))
    r = client.post("/billing/checkout", headers=h, json={"plan_code": "premium_mois", "provider": "simulation",
                                                          "phone": "+237 655 00 11 55"})
    assert r.status_code == 201, r.text
    client.get(f"/billing/payments/{r.json()['id']}", headers=h)
    assert client.get("/auth/me", headers=h).json()["phone_verified_at"]
    # Payé depuis un autre numéro : pas de vérification
    h2 = _h(_reg(client, "655001166"))
    r = client.post("/billing/checkout", headers=h2, json={"plan_code": "premium_mois", "provider": "simulation",
                                                           "phone": "699123451"})
    client.get(f"/billing/payments/{r.json()['id']}", headers=h2)
    assert client.get("/auth/me", headers=h2).json()["phone_verified_at"] is None


def test_mot_de_passe_oublie(client):
    _reg(client, "655001177")
    start = client.post("/auth/password/bip", json={"phone": "+237 655 00 11 77"}).json()
    body = {"check_id": start["check_id"], "secret": start["secret"], "new_password": "nouveau-mdp"}
    assert client.post("/auth/password/reset", json=body).status_code == 400  # pas encore bipé
    client.post("/passerelle/appels", headers=GW, json={"caller": "655001177"})
    r = client.post("/auth/password/reset", json=body)
    assert r.status_code == 200, r.text
    assert client.post("/auth/password/reset", json=body).status_code == 400  # une seule fois
    assert client.post("/auth/login", json={"phone": "655001177", "password": "motdepasse"}).status_code == 401
    assert client.post("/auth/login", json={"phone": "655001177", "password": "nouveau-mdp"}).status_code == 200
    # Numéro sans compte : même réponse au départ, mais pas de réinitialisation possible
    s2 = client.post("/auth/password/bip", json={"phone": "655009999"})
    assert s2.status_code == 201
    client.post("/passerelle/appels", headers=GW, json={"caller": "655009999"})
    assert client.post("/auth/password/reset", json={"check_id": s2.json()["check_id"], "secret": s2.json()["secret"],
                                                     "new_password": "nouveau-mdp"}).status_code == 400


def test_simulation_et_limite(client):
    _reg(client, "655001188")
    start = client.post("/auth/password/bip", json={"phone": "655001188"}).json()
    r = client.post(f"/auth/bip/{start['check_id']}/simulate", json={"secret": start["secret"]})
    assert r.json()["state"] == "confirmee"
    for _ in range(9):
        client.post("/auth/password/bip", json={"phone": "655001188"})
    assert client.post("/auth/password/bip", json={"phone": "655001188"}).status_code == 429
