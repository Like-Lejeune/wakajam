"""Remontée des données depuis l'application : traces GPS et signalements."""

import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from geoalchemy2.shape import from_shape
from shapely.geometry import Point
from sqlalchemy import or_, select, text
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.config import settings
from app.db.base import get_db
from app.models import Axis, Report, ReportVote, TrackPoint, Trip, User
from app.models.enums import AnnotationCategory, ReportStatus
from app.schemas.telemetry import (
    REPORTABLE,
    ReportIn,
    ReportOut,
    TelemetryBatchIn,
    TelemetryBatchOut,
    VoteIn,
)
from app.services.geo import MAX_DISTANCE_TO_AXIS_M, locate_on_axis, lonlat

router = APIRouter(tags=["telemetry"])

# Durée de vie d'un signalement sans nouvelle confirmation
REPORT_TTL = {
    AnnotationCategory.danger: timedelta(hours=3),
    AnnotationCategory.nid_de_poule: timedelta(days=30),
    AnnotationCategory.chaussee_degradee: timedelta(days=30),
    AnnotationCategory.autre: timedelta(hours=24),
}
# Deux signalements de même catégorie à moins de cette distance (en PK) sont fusionnés
MERGE_DISTANCE_M = 150
# Un signalement est retiré quand les « n'y est plus » dépassent les confirmations de cet écart
DENIALS_MARGIN = 2


@router.post("/telemetry/batch", response_model=TelemetryBatchOut)
def telemetry_batch(
    body: TelemetryBatchIn,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    """Lot de points d'un trajet. Rejouable sans doublon (même trajet, même instant)."""
    if settings.require_telemetry_consent and user.consent_telemetry_at is None:
        # 451 : l'application jette le lot au lieu de le renvoyer en boucle
        raise HTTPException(451, "Partage des trajets non autorisé par le conducteur")
    t = body.trip
    if db.get(Axis, t.axis_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")
    trip = db.get(Trip, t.id)
    if trip is None:
        trip = Trip(id=t.id, user_id=user.id, axis_id=t.axis_id, direction=t.direction, started_at=t.started_at)
        db.add(trip)
    elif trip.user_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Trajet d'un autre compte")
    if t.ended_at:
        trip.ended_at = t.ended_at
    if t.direction != "unknown":
        trip.direction = t.direction
    trip.processed = False
    db.flush()

    inserted = 0
    if body.points:
        rows = [
            {
                "trip_id": trip.id,
                "recorded_at": p.t,
                "geom": from_shape(Point(p.lon, p.lat), srid=4326),
                "speed_kmh": p.speed_kmh,
                "heading": p.heading,
                "accuracy_m": p.accuracy_m,
                "accel_z_peak": p.accel_peak,
                "accel_long_min": p.decel_min,
            }
            for p in body.points
        ]
        res = db.execute(
            insert(TrackPoint)
            .values(rows)
            .on_conflict_do_nothing(constraint="uq_track_points_trip_time")
            .returning(TrackPoint.id)
        )
        inserted = len(res.all())
        db.execute(
            text(
                """
                UPDATE track_points tp SET pk_m =
                    ST_LineLocatePoint(a.g, ST_Transform(tp.geom, :srid)) * ST_Length(a.g)
                FROM (SELECT ST_Transform(geom, :srid) AS g FROM axes WHERE id = :axis_id) a
                WHERE tp.trip_id = :trip_id AND tp.pk_m IS NULL
                """
            ),
            {"srid": settings.metric_srid, "axis_id": trip.axis_id, "trip_id": trip.id},
        )
    db.commit()
    return TelemetryBatchOut(trip_id=trip.id, received=len(body.points), inserted=inserted)


def _report_out(r: Report, merged: bool = False) -> ReportOut:
    lon, lat = lonlat(r.geom)
    return ReportOut(
        id=r.id, axis_id=r.axis_id, category=r.category, label=r.label, lon=lon, lat=lat,
        pk_m=r.pk_m, status=r.status, confirmations=r.confirmations, denials=r.denials,
        expires_at=r.expires_at, created_at=r.created_at, merged=merged,
    )


def _refresh_status(r: Report) -> None:
    if r.denials >= r.confirmations + DENIALS_MARGIN:
        r.status = ReportStatus.infirme
    elif r.confirmations + 1 >= r.confirmations_needed:  # l'auteur compte pour un
        r.status = ReportStatus.confirme
    else:
        r.status = ReportStatus.actif


@router.post("/reports", response_model=ReportOut, status_code=201)
def create_report(
    body: ReportIn,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if body.category not in REPORTABLE:
        raise HTTPException(422, "Catégorie non signalable depuis la route")
    existing = db.scalar(select(Report).where(Report.client_id == body.client_id))
    if existing is not None:  # envoi rejoué
        return _report_out(existing)
    if db.get(Axis, body.axis_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")

    pk_m, dist = locate_on_axis(db, body.axis_id, body.lon, body.lat)
    if dist > MAX_DISTANCE_TO_AXIS_M:
        raise HTTPException(422, f"Position à {dist:.0f} m de l'axe")
    now = datetime.now(timezone.utc)
    ttl = REPORT_TTL[body.category]

    # Même chose déjà signalée tout près : on confirme au lieu de créer un doublon
    twin = db.scalar(
        select(Report)
        .where(
            Report.axis_id == body.axis_id,
            Report.category == body.category,
            Report.status.in_([ReportStatus.actif, ReportStatus.confirme]),
            or_(Report.expires_at.is_(None), Report.expires_at > now),
            Report.pk_m.between(pk_m - MERGE_DISTANCE_M, pk_m + MERGE_DISTANCE_M),
        )
        .order_by(text("abs(pk_m - :pk)"))
        .params(pk=pk_m)
        .limit(1)
    )
    if twin is not None:
        if twin.user_id != user.id:
            twin.confirmations += 1
        twin.expires_at = now + ttl
        _refresh_status(twin)
        db.commit()
        return _report_out(twin, merged=True)

    r = Report(
        client_id=body.client_id, axis_id=body.axis_id, user_id=user.id, category=body.category,
        label=(body.label or "").strip() or None,
        geom=from_shape(Point(body.lon, body.lat), srid=4326), pk_m=pk_m,
        status=ReportStatus.actif, expires_at=now + ttl,
    )
    db.add(r)
    db.commit()
    db.refresh(r)
    return _report_out(r)


@router.post("/reports/{report_id}/vote", response_model=ReportOut)
def vote_report(
    report_id: uuid.UUID,
    body: VoteIn,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    """Réponse du conducteur à « le danger est-il toujours là ? »."""
    r = db.get(Report, report_id)
    if r is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Signalement introuvable")
    if r.user_id == user.id:
        return _report_out(r)  # l'auteur ne vote pas pour lui-même

    now = datetime.now(timezone.utc)
    vote = db.get(ReportVote, (r.id, user.id))
    if vote is None:
        db.add(ReportVote(report_id=r.id, user_id=user.id, still_there=body.still_there, voted_at=now))
    else:
        # Un seul vote par conducteur : on remplace l'ancien
        if vote.still_there:
            r.confirmations -= 1
        else:
            r.denials -= 1
        vote.still_there = body.still_there
        vote.voted_at = now
    if body.still_there:
        r.confirmations += 1
        r.expires_at = now + REPORT_TTL.get(r.category, timedelta(hours=24))
    else:
        r.denials += 1
    _refresh_status(r)
    db.commit()
    return _report_out(r)


@router.get("/axes/{axis_id}/reports", response_model=list[ReportOut])
def active_reports(
    axis_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(get_current_user),
):
    """Signalements en cours sur l'axe (non expirés, non infirmés), pour l'application et l'admin."""
    now = datetime.now(timezone.utc)
    rows = db.scalars(
        select(Report)
        .where(
            Report.axis_id == axis_id,
            Report.status.in_([ReportStatus.actif, ReportStatus.confirme]),
            or_(Report.expires_at.is_(None), Report.expires_at > now),
        )
        .order_by(Report.pk_m)
    ).all()
    return [_report_out(r) for r in rows]
