"""Calculs géographiques : point kilométrique, tronçon, conversion GeoJSON."""

from geoalchemy2.shape import to_shape
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.config import settings

# Distance max entre un point et l'axe pour qu'il soit accepté (mètres)
MAX_DISTANCE_TO_AXIS_M = 150

_LOCATE_SQL = text(
    """
    SELECT
        ST_LineLocatePoint(g, p) * ST_Length(g) AS pk_m,
        ST_Distance(g, p) AS dist_m
    FROM (
        SELECT ST_Transform(a.geom, :srid) AS g,
               ST_Transform(ST_SetSRID(ST_MakePoint(:lon, :lat), 4326), :srid) AS p
        FROM axes a WHERE a.id = :axis_id
    ) t
    """
)


class PointTooFarFromAxis(ValueError):
    pass


def locate_on_axis(db: Session, axis_id: int, lon: float, lat: float) -> tuple[float, float]:
    """Renvoie (pk_m, distance_m) d'un point projeté sur l'axe."""
    row = db.execute(
        _LOCATE_SQL, {"srid": settings.metric_srid, "lon": lon, "lat": lat, "axis_id": axis_id}
    ).one_or_none()
    if row is None:
        raise LookupError("Axe introuvable")
    return float(row.pk_m), float(row.dist_m)


def checked_pk(db: Session, axis_id: int, lon: float, lat: float) -> float:
    pk_m, dist_m = locate_on_axis(db, axis_id, lon, lat)
    if dist_m > MAX_DISTANCE_TO_AXIS_M:
        raise PointTooFarFromAxis(
            f"Point à {dist_m:.0f} m de l'axe (maximum {MAX_DISTANCE_TO_AXIS_M} m)"
        )
    return pk_m


def segment_for_pk(db: Session, axis_id: int, pk_m: float) -> int | None:
    return db.execute(
        text(
            "SELECT id FROM segments WHERE axis_id = :a AND pk_start_m <= :pk "
            "ORDER BY pk_start_m DESC LIMIT 1"
        ),
        {"a": axis_id, "pk": pk_m},
    ).scalar()


def lonlat(geom) -> tuple[float, float]:
    pt = to_shape(geom)
    return pt.x, pt.y
