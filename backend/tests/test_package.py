"""Paquet hors ligne et préférences vocales."""

COORDS = [[11.50, 3.87], [11.00, 3.85], [10.13, 3.80]]


def _axis(client, admin):
    r = client.post("/axes", headers=admin, json={"code": "PKG-TEST", "name": "Test paquet", "coordinates": COORDS})
    assert r.status_code == 201, r.text
    return r.json()


def test_paquet(client, admin, superviseur, agent):
    axis = _axis(client, admin)

    # Une annotation validée et un brouillon : seule la validée part dans le paquet
    a = client.post("/annotations", headers=agent, json={
        "axis_id": axis["id"], "category": "virage", "lon": 11.0, "lat": 3.85,
        "attributes": {"side": "droite", "advised_kmh": 40},
    }).json()
    client.post(f"/annotations/{a['id']}/submit", headers=agent)
    client.post(f"/annotations/{a['id']}/validate", headers=superviseur)
    client.post("/annotations", headers=agent, json={
        "axis_id": axis["id"], "category": "ecole", "lon": 10.6, "lat": 3.827,
    })

    r = client.get(f"/axes/{axis['id']}/package", headers=agent)
    assert r.status_code == 200
    pkg = r.json()
    assert pkg["format"] == 1
    assert [x["id"] for x in pkg["annotations"]] == [a["id"]]
    assert pkg["annotations"][0]["attributes"]["advised_kmh"] == 40

    # Sommets : premier à PK 0, dernier à la longueur de l'axe, PK croissants
    pks = [v[2] for v in pkg["vertices"]]
    assert pks[0] == 0 and abs(pks[-1] - pkg["axis"]["length_m"]) < 1
    assert pks == sorted(pks)
    assert len(pkg["segments"]) == axis["segment_count"]

    # Déjà à jour → 304
    r = client.get(f"/axes/{axis['id']}/package?since_version={pkg['version']}", headers=agent)
    assert r.status_code == 304
    r = client.get(f"/axes/{axis['id']}/package?since_version={pkg['version'] - 1}", headers=agent)
    assert r.status_code == 200


def test_preferences(client, agent):
    r = client.get("/me/preferences", headers=agent)
    assert r.status_code == 200 and r.json()["detail_level"] == "standard"

    body = {"profile": "chauffeur", "detail_level": "minimal",
            "enabled_categories": ["virage", "danger", "virage"]}
    r = client.put("/me/preferences", headers=agent, json=body)
    assert r.json()["enabled_categories"] == ["virage", "danger"]
    assert client.get("/me/preferences", headers=agent).json()["profile"] == "chauffeur"

    bad = {"enabled_categories": ["inconnue"]}
    assert client.put("/me/preferences", headers=agent, json=bad).status_code == 422
