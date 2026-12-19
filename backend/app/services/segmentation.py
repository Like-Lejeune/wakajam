"""Découpage d'un axe en tronçons de longueur fixe (par défaut 200 m)."""

from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.config import settings

_SEGMENT_SQL = text(
    """
    WITH l AS (
        SELECT id, g, ST_Length(g) AS len
        FROM (SELECT id, ST_Transform(geom, :srid) AS g FROM axes WHERE id = :axis_id) a
    ),
    cuts AS (
        SELECT l.id, l.g, l.len, s.i,
               s.i * :step AS start_m,
               LEAST((s.i + 1) * :step, l.len) AS end_m
        FROM l, generate_series(0, CEIL(l.len / :step)::int - 1) AS s(i)
    )
    INSERT INTO segments (axis_id, index, pk_start_m, pk_end_m, geom, created_at, updated_at)
    SELECT id, i, start_m, end_m,
           ST_Transform(ST_LineSubstring(g, start_m / len, end_m / len), 4326),
           now(), now()
    FROM cuts
    WHERE end_m > start_m
    """
)


def segment_axis(db: Session, axis_id: int, step_m: int | None = None) -> int:
    """Remplace les tronçons de l'axe, met à jour sa longueur et renvoie le nombre créé.

    Les annotations gardent leur PK ; leur lien vers un tronçon est recalculé.
    Ne commit pas : à l'appelant de le faire.
    """
    step = step_m or settings.segment_length_m
    srid = settings.metric_srid

    db.execute(text("UPDATE annotations SET segment_id = NULL WHERE axis_id = :id"), {"id": axis_id})
    db.execute(text("DELETE FROM segments WHERE axis_id = :id"), {"id": axis_id})
    db.execute(_SEGMENT_SQL, {"axis_id": axis_id, "srid": srid, "step": step})
    db.execute(
        text(
            "UPDATE axes SET length_m = ST_Length(ST_Transform(geom, :srid)), "
            "package_version = package_version + 1, updated_at = now() WHERE id = :id"
        ),
        {"srid": srid, "id": axis_id},
    )
    db.execute(
        text(
            """
            UPDATE annotations an SET segment_id = s.id
            FROM segments s
            WHERE an.axis_id = :id AND s.axis_id = :id
              AND an.pk_m >= s.pk_start_m AND an.pk_m < s.pk_end_m
            """
        ),
        {"id": axis_id},
    )
    return db.execute(
        text("SELECT count(*) FROM segments WHERE axis_id = :id"), {"id": axis_id}
    ).scalar_one()
