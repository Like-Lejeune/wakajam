import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from geoalchemy2.shape import from_shape
from shapely.geometry import Point
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import REVIEWERS, STAFF, require_roles
from app.db.base import get_db
from app.models import Annotation, AnnotationHistory, Axis, User
from app.models.enums import AnnotationCategory, AnnotationSource, AnnotationStatus
from app.schemas.annotation import (
    AnnotationCreate,
    AnnotationOut,
    AnnotationUpdate,
    HistoryOut,
    ReviewIn,
)
from app.services import annotations as rules
from app.services.geo import PointTooFarFromAxis, checked_pk, lonlat, segment_for_pk

router = APIRouter(prefix="/annotations", tags=["annotations"])


def _out(a: Annotation) -> AnnotationOut:
    lon, lat = lonlat(a.geom)
    return AnnotationOut(
        id=a.id, axis_id=a.axis_id, segment_id=a.segment_id, category=a.category,
        lon=lon, lat=lat, pk_m=a.pk_m, pk_end_m=a.pk_end_m, direction=a.direction,
        attributes=a.attributes, voice_note=a.voice_note, photo_url=a.photo_url,
        survey_video_id=a.survey_video_id, video_offset_ms=a.video_offset_ms,
        source=a.source, status=a.status, author_id=a.author_id,
        validator_id=a.validator_id, validated_at=a.validated_at,
        review_comment=a.review_comment, version=a.version,
        created_at=a.created_at, updated_at=a.updated_at,
    )


def _get(db: Session, annotation_id: uuid.UUID) -> Annotation:
    a = db.get(Annotation, annotation_id)
    if a is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Annotation introuvable")
    return a


def _pk(db: Session, axis_id: int, lon: float, lat: float) -> float:
    try:
        return checked_pk(db, axis_id, lon, lat)
    except PointTooFarFromAxis as e:
        raise HTTPException(422, str(e))
    except LookupError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")


@router.post("", response_model=AnnotationOut, status_code=201)
def create_annotation(
    body: AnnotationCreate,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    if db.get(Axis, body.axis_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")
    pk_m = _pk(db, body.axis_id, body.lon, body.lat)
    pk_end_m = None
    if body.end_lon is not None and body.end_lat is not None:
        pk_end_m = _pk(db, body.axis_id, body.end_lon, body.end_lat)
        pk_m, pk_end_m = min(pk_m, pk_end_m), max(pk_m, pk_end_m)

    a = Annotation(
        axis_id=body.axis_id,
        segment_id=segment_for_pk(db, body.axis_id, pk_m),
        category=body.category,
        pk_m=pk_m,
        pk_end_m=pk_end_m,
        geom=from_shape(Point(body.lon, body.lat), srid=4326),
        direction=body.direction,
        attributes=body.attributes,
        voice_note=body.voice_note,
        photo_url=body.photo_url,
        survey_video_id=body.survey_video_id,
        video_offset_ms=body.video_offset_ms,
        source=AnnotationSource.agent,
        status=AnnotationStatus.brouillon,
        author_id=user.id,
        version=1,
    )
    db.add(a)
    db.flush()
    rules.record(db, a, user, "create")
    db.commit()
    db.refresh(a)
    return _out(a)


@router.get("", response_model=list[AnnotationOut])
def list_annotations(
    axis_id: int,
    status_: AnnotationStatus | None = Query(default=None, alias="status"),
    category: AnnotationCategory | None = None,
    pk_from: float | None = None,
    pk_to: float | None = None,
    mine: bool = False,
    limit: int = Query(default=500, le=2000),
    offset: int = 0,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    q = select(Annotation).where(Annotation.axis_id == axis_id)
    if status_:
        q = q.where(Annotation.status == status_)
    if category:
        q = q.where(Annotation.category == category)
    if pk_from is not None:
        q = q.where(Annotation.pk_m >= pk_from)
    if pk_to is not None:
        q = q.where(Annotation.pk_m <= pk_to)
    if mine:
        q = q.where(Annotation.author_id == user.id)
    q = q.order_by(Annotation.pk_m).limit(limit).offset(offset)
    return [_out(a) for a in db.scalars(q).all()]


@router.get("/{annotation_id}", response_model=AnnotationOut)
def get_annotation(
    annotation_id: uuid.UUID,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    return _out(_get(db, annotation_id))


@router.patch("/{annotation_id}", response_model=AnnotationOut)
def update_annotation(
    annotation_id: uuid.UUID,
    body: AnnotationUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    a = _get(db, annotation_id)
    rules.ensure_can_edit(a, user)
    data = body.model_dump(exclude_unset=True)

    lon, lat = data.pop("lon", None), data.pop("lat", None)
    if (lon is None) != (lat is None):
        raise HTTPException(422, "Fournir lon et lat ensemble")
    if lon is not None:
        a.pk_m = _pk(db, a.axis_id, lon, lat)
        a.segment_id = segment_for_pk(db, a.axis_id, a.pk_m)
        a.geom = from_shape(Point(lon, lat), srid=4326)
    for field, value in data.items():
        setattr(a, field, value)

    was_published = a.status == AnnotationStatus.validee
    if was_published:
        # Une donnée publiée modifiée repasse en revue
        a.status = AnnotationStatus.soumise
        rules.bump_package(db, a.axis_id)
    a.version += 1
    rules.record(db, a, user, "update")
    db.commit()
    db.refresh(a)
    return _out(a)


@router.post("/{annotation_id}/submit", response_model=AnnotationOut)
def submit_annotation(
    annotation_id: uuid.UUID,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    a = _get(db, annotation_id)
    rules.ensure_can_edit(a, user)
    rules.ensure_status(a, rules.EDITABLE_BY_AUTHOR, "soumettre")
    a.status = AnnotationStatus.soumise
    rules.record(db, a, user, "submit")
    db.commit()
    db.refresh(a)
    return _out(a)


@router.post("/{annotation_id}/validate", response_model=AnnotationOut)
def validate_annotation(
    annotation_id: uuid.UUID,
    body: ReviewIn | None = None,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*REVIEWERS)),
):
    a = _get(db, annotation_id)
    rules.ensure_status(a, rules.REVIEWABLE, "valider")
    a.status = AnnotationStatus.validee
    a.validator_id = user.id
    a.validated_at = datetime.now(timezone.utc)
    a.review_comment = body.comment if body else None
    rules.bump_package(db, a.axis_id)
    rules.record(db, a, user, "validate")
    db.commit()
    db.refresh(a)
    return _out(a)


@router.post("/{annotation_id}/reject", response_model=AnnotationOut)
def reject_annotation(
    annotation_id: uuid.UUID,
    body: ReviewIn,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*REVIEWERS)),
):
    if not body.comment:
        raise HTTPException(422, "Un commentaire est requis pour un rejet")
    a = _get(db, annotation_id)
    rules.ensure_status(a, rules.REVIEWABLE, "rejeter")
    a.status = AnnotationStatus.rejetee
    a.review_comment = body.comment
    rules.record(db, a, user, "reject")
    db.commit()
    db.refresh(a)
    return _out(a)


@router.delete("/{annotation_id}", status_code=204)
def delete_annotation(
    annotation_id: uuid.UUID,
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    a = _get(db, annotation_id)
    rules.ensure_can_edit(a, user)
    if a.status == AnnotationStatus.validee:
        rules.bump_package(db, a.axis_id)
    db.delete(a)
    db.commit()


@router.get("/{annotation_id}/history", response_model=list[HistoryOut])
def annotation_history(
    annotation_id: uuid.UUID,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    _get(db, annotation_id)
    rows = db.scalars(
        select(AnnotationHistory)
        .where(AnnotationHistory.annotation_id == annotation_id)
        .order_by(AnnotationHistory.id)
    ).all()
    return [
        HistoryOut(
            version=h.version, action=h.action, changed_by=h.changed_by,
            changed_at=h.changed_at, snapshot=h.snapshot,
        )
        for h in rows
    ]
