"""Remontée des traces GPS et signalements communautaires."""

import uuid
from datetime import datetime, timedelta, timezone

COORDS = [[11.50, 3.87], [11.40, 3.86]]


def _axis(client, admin):
    existing = [a for a in client.get("/axes", headers=admin).json() if a["code"] == "TEL-TEST"]
    if existing:
        return existing[0]["id"]
    r = client.post("/axes", headers=admin, json={"code": "TEL-TEST", "name": "Test télémétrie", "coordinates": COORDS})
    assert r.status_code == 201, r.text
    return r.json()["id"]


def test_lot_de_points_rejouable(client, admin, agent, agent2):
    axis_id = _axis(client, admin)
    trip_id = str(uuid.uuid4())
    t0 = datetime(2026, 12, 7, 7, 0, tzinfo=timezone.utc)
    points = [
        {"t": (t0 + timedelta(seconds=i)).isoformat(), "lon": 11.50 - i * 0.0002, "lat": 3.87 - i * 0.00002,
         "speed_kmh": 80, "accuracy_m": 5, "accel_peak": 1.2}
        for i in range(10)
    ]
    body = {"trip": {"id": trip_id, "axis_id": axis_id, "direction": "forward", "started_at": t0.isoformat()},
            "points": points}

    r = client.post("/telemetry/batch", headers=agent, json=body)
    assert r.status_code == 200, r.text
    assert r.json() == {"trip_id": trip_id, "received": 10, "inserted": 10}

    # Même lot renvoyé (réseau coupé pendant la réponse) : aucun doublon
    r = client.post("/telemetry/batch", headers=agent, json=body)
    assert r.json()["inserted"] == 0

    # Un autre compte ne peut pas écrire dans ce trajet
    assert client.post("/telemetry/batch", headers=agent2, json=body).status_code == 403

    # Lot suivant avec la fin du trajet
    body2 = {"trip": {**body["trip"], "ended_at": (t0 + timedelta(seconds=20)).isoformat()},
             "points": [{"t": (t0 + timedelta(seconds=10)).isoformat(), "lon": 11.498, "lat": 3.8698}]}
    assert client.post("/telemetry/batch", headers=agent, json=body2).json()["inserted"] == 1


def test_signalements(client, admin, agent, agent2, superviseur):
    axis_id = _axis(client, admin)

    def report(headers, category="nid_de_poule", lon=11.45, lat=3.865, client_id=None, label=None):
        return client.post("/reports", headers=headers, json={
            "client_id": client_id or str(uuid.uuid4()), "axis_id": axis_id, "category": category,
            "lon": lon, "lat": lat, "label": label,
        })

    # Catégorie non signalable depuis la route, ou position loin de l'axe
    assert report(agent, category="ecole").status_code == 422
    assert report(agent, lat=3.90).status_code == 422

    cid = str(uuid.uuid4())
    r = report(agent, client_id=cid)
    assert r.status_code == 201, r.text
    first = r.json()
    assert first["status"] == "actif" and first["merged"] is False
    assert 5000 < first["pk_m"] < 6000

    # Envoi rejoué : même signalement
    assert report(agent, client_id=cid).json()["id"] == first["id"]

    # Un autre conducteur signale la même chose 50 m plus loin : fusion et confirmation
    r = report(agent2, lon=11.4495)
    assert r.json()["id"] == first["id"] and r.json()["merged"] is True
    assert r.json()["confirmations"] == 1 and r.json()["status"] == "confirme"

    # Danger différent au même endroit : signalement séparé
    d = report(agent2, category="danger", label="camion en panne").json()
    assert d["id"] != first["id"] and d["label"] == "camion en panne"

    active = client.get(f"/axes/{axis_id}/reports", headers=agent).json()
    assert {x["id"] for x in active} == {first["id"], d["id"]}

    # « N'y est plus » : retiré quand les infirmations dépassent les confirmations de 2
    for headers in (agent, superviseur, admin):
        client.post(f"/reports/{d['id']}/vote", headers=headers, json={"still_there": False})
    again = client.post(f"/reports/{d['id']}/vote", headers=agent, json={"still_there": False}).json()
    assert again["status"] == "infirme" and again["denials"] == 3  # un seul vote par conducteur
    # L'auteur ne vote pas pour lui-même
    assert client.post(f"/reports/{d['id']}/vote", headers=agent2, json={"still_there": True}).json()["confirmations"] == 0
    active = client.get(f"/axes/{axis_id}/reports", headers=agent).json()
    assert [x["id"] for x in active] == [first["id"]]
