"""Identification minimale à l'inscription : numéro normalisé, code SMS, conditions, mot de passe oublié."""

import pytest
from sqlalchemy import update

from app.core.phone import InvalidPhone, normalize_phone
from app.db.base import SessionLocal
from app.models import PhoneCode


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


def _code(client, phone, purpose="inscription"):
    r = client.post("/auth/code", json={"phone": phone, "purpose": purpose})
    assert r.status_code == 202, r.text
    return r.json()["debug_code"]


def _reg(client, phone, code, **extra):
    body = {"phone": phone, "full_name": "  Awa   Bello ", "password": "motdepasse", "code": code,
            "accept_terms": True, **extra}
    return client.post("/auth/register", json=body)


def _age_codes(phone, seconds=120):
    """Fait comme si le dernier code avait été demandé il y a un moment (délai entre deux SMS)."""
    from datetime import timedelta
    with SessionLocal() as db:
        db.execute(update(PhoneCode).where(PhoneCode.phone == phone)
                   .values(created_at=PhoneCode.created_at - timedelta(seconds=seconds)))
        db.commit()


def test_inscription_complete(client):
    code = _code(client, "+237 655 00 11 22")
    assert _reg(client, "655001122", code, accept_terms=False).status_code == 422
    r = _reg(client, "655 00 11 22", code)
    assert r.status_code == 201, r.text
    me = client.get("/auth/me", headers={"Authorization": f"Bearer {r.json()['access_token']}"}).json()
    assert me["phone"] == "655001122" and me["full_name"] == "Awa Bello" and me["phone_verified_at"]
    # Le code ne resert pas ; connexion avec une autre écriture du numéro
    assert client.post("/auth/login", json={"phone": "+237655001122", "password": "motdepasse"}).status_code == 200


def test_sans_code_ou_mauvais_code(client):
    phone = "655001133"
    assert _reg(client, phone, "123456").status_code == 400  # aucun code demandé
    code = _code(client, phone)
    wrong = "000000" if code != "000000" else "111111"
    for i in range(4):
        r = _reg(client, phone, wrong)
        assert r.status_code == 400 and "restant" in r.json()["detail"]
    assert _reg(client, phone, wrong).status_code == 400  # 5e essai : épuisé
    assert _reg(client, phone, code).status_code == 400  # même le bon code est désormais refusé


def test_delai_entre_deux_codes(client):
    phone = "655001144"
    first = _code(client, phone)
    r = client.post("/auth/code", json={"phone": phone})
    assert r.status_code == 429 and "Retry-After" in r.headers
    _age_codes(phone)
    second = _code(client, phone)
    if first != second:
        assert _reg(client, phone, first).status_code == 400  # l'ancien code est annulé
    assert _reg(client, phone, second).status_code == 201


def test_mot_de_passe_oublie(client):
    phone = "655001155"
    assert _reg(client, phone, _code(client, phone)).status_code == 201
    _age_codes(phone)
    code = _code(client, phone, "mot_de_passe")
    r = client.post("/auth/password/reset", json={"phone": "+237 655 00 11 55", "code": code, "new_password": "nouveau-mdp"})
    assert r.status_code == 200, r.text
    assert client.post("/auth/login", json={"phone": phone, "password": "motdepasse"}).status_code == 401
    assert client.post("/auth/login", json={"phone": phone, "password": "nouveau-mdp"}).status_code == 200
    # Numéro inconnu : même réponse, mais rien ne permet de réinitialiser
    unknown = _code(client, "655009999", "mot_de_passe")
    assert client.post("/auth/password/reset", json={"phone": "655009999", "code": unknown,
                                                     "new_password": "nouveau-mdp"}).status_code == 400
