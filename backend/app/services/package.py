"""Paquet hors ligne d'un axe : tout ce dont l'application a besoin pour rouler sans réseau.

Les sommets du tracé portent leur point kilométrique calculé ici (projection métrique),
pour que l'application obtienne exactement les mêmes PK que le serveur.
"""

from datetime import datetime, timezone

from sqlalchemy import select, text
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import Annotation, Axis, Segment
from app.models.enums import AnnotationStatus
from app.services.geo import lonlat

PACKAGE_FORMAT = 1

_VERTICES_SQL = text(
    """
    WITH a AS (
        SELECT geom, ST_Transform(geom, :srid) AS g FROM axes WHERE id = :axis_id
    )
    SELECT ST_X(d.geom) AS lon, ST_Y(d.geom) AS lat,
           ST_LineLocatePoint(a.g, ST_Transform(d.geom, :srid)) * ST_Length(a.g) AS pk
    FROM a, ST_DumpPoints(a.geom) AS d
    ORDER BY d.path[1]
    """
)


def build_package(db: Session, axis: Axis) -> dict:
    vertices = [
        [round(r.lon, 7), round(r.lat, 7), round(r.pk, 1)]
        for r in db.execute(_VERTICES_SQL, {"srid": settings.metric_srid, "axis_id": axis.id})
    ]
    segments = [
        {
            "index": s.index,
            "pk_start_m": round(s.pk_start_m, 1),
            "pk_end_m": round(s.pk_end_m, 1),
            "speed_limit_kmh": s.speed_limit_kmh,
            "zone_type": s.zone_type,
        }
        for s in db.scalars(
            select(Segment).where(Segment.axis_id == axis.id).order_by(Segment.index)
        )
    ]
    annotations = []
    for a in db.scalars(
        select(Annotation)
        .where(Annotation.axis_id == axis.id, Annotation.status == AnnotationStatus.validee)
        .order_by(Annotation.pk_m)
    ):
        lon, lat = lonlat(a.geom)
        annotations.append(
            {
                "id": str(a.id),
                "category": a.category.value,
                "pk_m": round(a.pk_m, 1),
                "pk_end_m": round(a.pk_end_m, 1) if a.pk_end_m is not None else None,
                "direction": a.direction,
                "attributes": a.attributes,
                "voice_note": a.voice_note,
                "lon": round(lon, 7),
                "lat": round(lat, 7),
            }
        )
    return {
        "format": PACKAGE_FORMAT,
        "version": axis.package_version,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "axis": {
            "id": axis.id,
            "code": axis.code,
            "name": axis.name,
            "length_m": round(axis.length_m or 0, 1),
        },
        "vertices": vertices,
        "segments": segments,
        "annotations": annotations,
    }
