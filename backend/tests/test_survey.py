"""Vidéos de relevé : envoi, trace GPS, lecture par plages, recalage."""

import io

COORDS = [[11.50, 3.87], [11.40, 3.86]]
VIDEO = bytes(range(256)) * 400  # 102 400 octets : le contenu n'est pas décodé par l'API

GPX = b"""<?xml version="1.0"?>
<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
 <trk><trkseg>
  <trkpt lat="3.8700" lon="11.5000"><time>2026-12-07T07:00:00Z</time></trkpt>
  <trkpt lat="3.8690" lon="11.4900"><time>2026-12-07T07:00:40Z</time></trkpt>
  <trkpt lat="3.8680" lon="11.4800"><time>2026-12-07T07:01:20Z</time></trkpt>
 </trkseg></trk>
</gpx>"""


def _axis(client, admin):
    r = client.post("/axes", headers=admin, json={"code": "VID-TEST", "name": "Test vidéo", "coordinates": COORDS})
    assert r.status_code == 201, r.text
    return r.json()["id"]


def _upload(client, headers, axis_id, track=GPX, ctype="video/mp4", started="2026-12-07T07:00:10Z"):
    files = {"video": ("releve.mp4", io.BytesIO(VIDEO), ctype)}
    if track is not None:
        files["track"] = ("trace.gpx", io.BytesIO(track), "application/gpx+xml")
    return client.post(
        "/survey-videos", headers=headers, files=files,
        data={"axis_id": str(axis_id), "direction": "forward", "started_at": started},
    )


def test_parcours_video(client, admin, superviseur, agent):
    axis_id = _axis(client, admin)

    assert _upload(client, agent, axis_id, ctype="image/png").status_code == 415
    assert _upload(client, agent, axis_id, track=b"<gpx><oops").status_code == 422

    r = _upload(client, agent, axis_id)
    assert r.status_code == 201, r.text
    v = r.json()
    assert v["track_points"] == 3 and v["size_bytes"] == len(VIDEO)
    assert 0 <= v["pk_min"] < v["pk_max"] < 3000

    d = client.get(f"/survey-videos/{v['id']}", headers=agent).json()
    # Vidéo démarrée 10 s après le premier point GPS
    assert [p["offset_ms"] for p in d["track"]] == [-10000, 30000, 70000]
    assert d["track"][1]["speed_kmh"] > 50  # vitesse déduite des positions
    assert all(p["distance_to_axis_m"] < 150 for p in d["track"])

    # Lecture : jeton dans l'URL, plages d'octets
    path = d["stream_url"].split("://", 1)[1].split("/", 1)[1]
    url = "/" + path
    full = client.get(url)
    assert full.status_code == 200 and full.content == VIDEO
    part = client.get(url, headers={"Range": "bytes=100-199"})
    assert part.status_code == 206 and part.content == VIDEO[100:200]
    assert part.headers["content-range"] == f"bytes 100-199/{len(VIDEO)}"
    assert client.get(url, headers={"Range": "bytes=-50"}).content == VIDEO[-50:]
    assert client.get(url, headers={"Range": f"bytes={len(VIDEO)}-"}).status_code == 416

    # Le jeton vidéo ne vaut que pour cette vidéo, et pas pour l'API ; le jeton API ne vaut pas pour la vidéo
    token = url.split("token=")[1]
    assert client.get(f"/survey-videos/{v['id']}/stream?token=faux").status_code == 401
    assert client.get("/axes", headers={"Authorization": f"Bearer {token}"}).status_code == 401
    api_token = agent["Authorization"].split()[1]
    assert client.get(f"/survey-videos/{v['id']}/stream?token={api_token}").status_code == 401

    # Recalage : la trace glisse de 2 s
    client.post(f"/survey-videos/{v['id']}/resync", headers=agent, json={"shift_ms": 2000})
    d2 = client.get(f"/survey-videos/{v['id']}", headers=agent).json()
    assert [p["offset_ms"] for p in d2["track"]] == [-12000, 28000, 68000]

    # Annotation liée à un instant de la vidéo
    a = client.post("/annotations", headers=agent, json={
        "axis_id": axis_id, "category": "virage", "lon": 11.49, "lat": 3.869,
        "survey_video_id": v["id"], "video_offset_ms": 28000,
    }).json()
    listed = client.get(f"/survey-videos?axis_id={axis_id}", headers=agent).json()
    assert listed[0]["annotations"] == 1

    # Suppression réservée au superviseur ; l'annotation reste, sans lien vidéo
    assert client.delete(f"/survey-videos/{v['id']}", headers=agent).status_code == 403
    assert client.delete(f"/survey-videos/{v['id']}", headers=superviseur).status_code == 204
    assert client.get(f"/annotations/{a['id']}", headers=agent).json()["survey_video_id"] is None
    assert client.get(url).status_code == 404


def test_trace_json_ajoutee_apres(client, admin, agent):
    axis_id = client.get("/axes", headers=agent).json()
    axis_id = next(a["id"] for a in axis_id if a["code"] == "VID-TEST")
    v = _upload(client, agent, axis_id, track=None).json()
    assert v["track_points"] == 0
    track = b'{"points": [{"offset_ms": 0, "lon": 11.5, "lat": 3.87}, {"offset_ms": 1000, "lon": 11.4999, "lat": 3.87}]}'
    r = client.post(f"/survey-videos/{v['id']}/track", headers=agent,
                    files={"track": ("trace.json", io.BytesIO(track), "application/json")})
    assert r.status_code == 200 and r.json()["track_points"] == 2
