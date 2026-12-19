"""Lecture des traces GPS de relevé (GPX ou JSON) et calcul de leur PK sur l'axe."""

import json
from dataclasses import dataclass
from datetime import datetime, timezone

from defusedxml import ElementTree as SafeET
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.config import settings


class TrackFormatError(ValueError):
    pass


@dataclass
class RawPoint:
    lon: float
    lat: float
    time: datetime | None = None
    offset_ms: int | None = None
    speed_kmh: float | None = None


def _parse_time(s: str) -> datetime:
    dt = datetime.fromisoformat(s.strip().replace("Z", "+00:00"))
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def parse_gpx(data: bytes) -> list[RawPoint]:
    try:
        root = SafeET.fromstring(data)
    except Exception as e:  # XML invalide ou dangereux
        raise TrackFormatError(f"GPX illisible : {e}") from e
    points: list[RawPoint] = []
    for el in root.iter():
        if _local(el.tag) != "trkpt":
            continue
        try:
            lat, lon = float(el.attrib["lat"]), float(el.attrib["lon"])
        except (KeyError, ValueError):
            continue
        p = RawPoint(lon=lon, lat=lat)
        for child in el.iter():
            name = _local(child.tag)
            if name == "time" and child.text:
                p.time = _parse_time(child.text)
            elif name == "speed" and child.text:  # m/s (GPX 1.0 ou extensions)
                try:
                    p.speed_kmh = float(child.text) * 3.6
                except ValueError:
                    pass
        points.append(p)
    return points


def parse_json(data: bytes) -> list[RawPoint]:
    """Format : [{"time": "...", "lon": ..., "lat": ..., "speed_kmh": ...}, ...]
    ou {"points": [...]}, avec "offset_ms" à la place de "time" si la trace est déjà calée."""
    try:
        doc = json.loads(data)
    except json.JSONDecodeError as e:
        raise TrackFormatError(f"JSON illisible : {e}") from e
    items = doc.get("points") if isinstance(doc, dict) else doc
    if not isinstance(items, list):
        raise TrackFormatError("Liste de points attendue")
    out = []
    for i, it in enumerate(items):
        try:
            out.append(
                RawPoint(
                    lon=float(it["lon"]),
                    lat=float(it["lat"]),
                    time=_parse_time(it["time"]) if it.get("time") else None,
                    offset_ms=int(it["offset_ms"]) if it.get("offset_ms") is not None else None,
                    speed_kmh=float(it["speed_kmh"]) if it.get("speed_kmh") is not None else None,
                )
            )
        except (KeyError, TypeError, ValueError) as e:
            raise TrackFormatError(f"Point {i} invalide : {e}") from e
    return out


def parse_track(filename: str, data: bytes) -> list[RawPoint]:
    name = filename.lower()
    if name.endswith(".gpx"):
        points = parse_gpx(data)
    elif name.endswith(".json") or name.endswith(".geojson"):
        points = parse_json(data)
    else:
        raise TrackFormatError("Formats acceptés : .gpx ou .json")
    if len(points) < 2:
        raise TrackFormatError("La trace contient moins de 2 points")
    return points


def offsets_for(points: list[RawPoint], started_at: datetime) -> list[int]:
    """Décalage de chaque point par rapport à la première image de la vidéo."""
    if all(p.offset_ms is not None for p in points):
        return [p.offset_ms for p in points]  # type: ignore[misc]
    if any(p.time is None for p in points):
        raise TrackFormatError("Chaque point doit avoir une heure (time) ou un offset_ms")
    return [round((p.time - started_at).total_seconds() * 1000) for p in points]  # type: ignore[operator]


def fill_speeds(points: list[RawPoint], offsets: list[int]) -> None:
    """Complète la vitesse manquante à partir de la distance entre points successifs."""
    from math import cos, hypot, radians

    for i in range(1, len(points)):
        p, q = points[i - 1], points[i]
        if q.speed_kmh is not None:
            continue
        dt = (offsets[i] - offsets[i - 1]) / 1000
        if dt <= 0:
            continue
        dx = (q.lon - p.lon) * 111320 * cos(radians(q.lat))
        dy = (q.lat - p.lat) * 110574
        q.speed_kmh = hypot(dx, dy) / dt * 3.6


def compute_track_pk(db: Session, video_id, axis_id: int) -> None:
    """PK et distance à l'axe de chaque point de la trace (calcul métrique, comme les annotations)."""
    db.execute(
        text(
            """
            UPDATE survey_track_points tp SET
                pk_m = ST_LineLocatePoint(a.g, ST_Transform(tp.geom, :srid)) * ST_Length(a.g),
                distance_to_axis_m = ST_Distance(a.g, ST_Transform(tp.geom, :srid))
            FROM (SELECT ST_Transform(geom, :srid) AS g FROM axes WHERE id = :axis_id) a
            WHERE tp.video_id = :video_id
            """
        ),
        {"srid": settings.metric_srid, "axis_id": axis_id, "video_id": video_id},
    )
