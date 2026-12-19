"""Parcours complet : axe, découpage, annotation, soumission, validation."""

# Tracé simplifié Yaoundé → Douala (longitude, latitude)
COORDS = [[11.50, 3.87], [11.00, 3.85], [10.13, 3.80], [9.70, 4.05]]


def test_login_refuse(client):
    r = client.post("/auth/login", json={"phone": "600000001", "password": "faux"})
    assert r.status_code == 401


def test_sans_jeton(client):
    assert client.get("/axes").status_code == 401


def test_parcours_complet(client, admin, superviseur, agent, agent2):
    # Seul l'admin crée un axe
    body = {"code": "YDE-DLA", "name": "Yaoundé–Douala", "coordinates": COORDS}
    assert client.post("/axes", json=body, headers=agent).status_code == 403
    r = client.post("/axes", json=body, headers=admin)
    assert r.status_code == 201, r.text
    axis = r.json()
    assert axis["segment_count"] > 1000
    assert 200_000 < axis["length_m"] < 215_000
    assert client.post("/axes", json=body, headers=admin).status_code == 409

    # Tronçons en GeoJSON, filtrés par PK
    r = client.get(f"/axes/{axis['id']}/segments?pk_from=0&pk_to=1000", headers=agent)
    feats = r.json()["features"]
    assert len(feats) == 5 and feats[0]["properties"]["pk_start_m"] == 0

    # Un point trop loin de l'axe est refusé
    far = {"axis_id": axis["id"], "category": "virage", "lon": 11.3, "lat": 4.5}
    assert client.post("/annotations", json=far, headers=agent).status_code == 422

    # L'agent crée une annotation : PK et tronçon calculés automatiquement
    ann = {
        "axis_id": axis["id"], "category": "limitation_vitesse",
        "lon": 11.0, "lat": 3.85, "attributes": {"limit_kmh": 60},
        "voice_note": "Entrée de village",
    }
    r = client.post("/annotations", json=ann, headers=agent)
    assert r.status_code == 201, r.text
    a = r.json()
    assert a["status"] == "brouillon" and a["segment_id"] is not None
    assert 55_000 < a["pk_m"] < 57_000

    # Un autre agent ne peut pas la modifier
    assert client.patch(f"/annotations/{a['id']}", json={"voice_note": "x"}, headers=agent2).status_code == 403

    # Le superviseur ne peut pas valider un brouillon
    assert client.post(f"/annotations/{a['id']}/validate", headers=superviseur).status_code == 409

    # Soumission, rejet (commentaire obligatoire), correction, resoumission
    assert client.post(f"/annotations/{a['id']}/submit", headers=agent).json()["status"] == "soumise"
    assert client.patch(f"/annotations/{a['id']}", json={"voice_note": "x"}, headers=agent).status_code == 409
    assert client.post(f"/annotations/{a['id']}/reject", json={}, headers=superviseur).status_code == 422
    r = client.post(f"/annotations/{a['id']}/reject", json={"comment": "Limite à vérifier"}, headers=superviseur)
    assert r.json()["status"] == "rejetee"
    r = client.patch(f"/annotations/{a['id']}", json={"attributes": {"limit_kmh": 50}}, headers=agent)
    assert r.json()["version"] == 2
    client.post(f"/annotations/{a['id']}/submit", headers=agent)

    # L'agent ne peut pas valider ; le superviseur oui, et le paquet de l'axe change de version
    assert client.post(f"/annotations/{a['id']}/validate", headers=agent).status_code == 403
    before = client.get(f"/axes/{axis['id']}", headers=admin).json()["package_version"]
    r = client.post(f"/annotations/{a['id']}/validate", headers=superviseur)
    assert r.json()["status"] == "validee" and r.json()["validator_id"]
    after = client.get(f"/axes/{axis['id']}", headers=admin).json()["package_version"]
    assert after == before + 1

    # Filtres et historique
    r = client.get(f"/annotations?axis_id={axis['id']}&status=validee", headers=agent)
    assert [x["id"] for x in r.json()] == [a["id"]]
    hist = client.get(f"/annotations/{a['id']}/history", headers=agent).json()
    assert [h["action"] for h in hist] == ["create", "submit", "reject", "update", "submit", "validate"]

    # Un redécoupage garde le lien annotation → tronçon
    client.post(f"/axes/{axis['id']}/segment", headers=admin)
    assert client.get(f"/annotations/{a['id']}", headers=agent).json()["segment_id"] is not None


def test_zone_avec_debut_et_fin(client, agent):
    axis_id = next(a["id"] for a in client.get("/axes", headers=agent).json() if a["code"] == "YDE-DLA")
    r = client.post("/annotations", headers=agent, json={
        "axis_id": axis_id, "category": "village",
        "lon": 10.6, "lat": 3.827, "end_lon": 10.5, "end_lat": 3.8213,
    })
    assert r.status_code == 201, r.text
    a = r.json()
    assert a["pk_end_m"] > a["pk_m"]


def test_creation_utilisateur(client, admin, agent):
    new = {"phone": "600000099", "role": "agent", "password": "motdepasse99"}
    assert client.post("/users", json=new, headers=agent).status_code == 403
    assert client.post("/users", json=new, headers=admin).status_code == 201
    assert client.post("/users", json=new, headers=admin).status_code == 409
