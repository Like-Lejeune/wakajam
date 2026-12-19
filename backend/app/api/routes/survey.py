import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, Request, UploadFile, status
from geoalchemy2.shape import from_shape
from shapely.geometry import Point
from sqlalchemy import delete, func, select, text
from sqlalchemy.orm import Session

from app.api.deps import REVIEWERS, STAFF, require_roles
from app.core.security import create_media_token, verify_media_token
from app.db.base import get_db
from app.models import Annotation, Axis, SurveyTrackPoint, SurveyVideo, User
from app.schemas.survey import DurationIn, ResyncIn, SurveyVideoDetail, SurveyVideoOut, TrackPointOut
from app.services import media
from app.services.geo import lonlat
from app.services.tracks import TrackFormatError, compute_track_pk, fill_speeds, offsets_for, parse_track

router = APIRouter(prefix="/survey-videos", tags=["survey-videos"])

MAX_TRACK_BYTES = 20 * 1024 * 1024


def _get(db: Session, video_id: uuid.UUID) -> SurveyVideo:
    v = db.get(SurveyVideo, video_id)
    if v is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vidéo introuvable")
    return v


def _out(db: Session, v: SurveyVideo) -> SurveyVideoOut:
    stats = db.execute(
        select(func.count(), func.min(SurveyTrackPoint.pk_m), func.max(SurveyTrackPoint.pk_m)).where(
            SurveyTrackPoint.video_id == v.id
        )
    ).one()
    n_ann = db.scalar(select(func.count()).select_from(Annotation).where(Annotation.survey_video_id == v.id))
    return SurveyVideoOut(
        id=v.id, axis_id=v.axis_id, direction=v.direction, original_filename=v.original_filename,
        content_type=v.content_type, size_bytes=v.size_bytes, started_at=v.started_at,
        duration_ms=v.duration_ms, recorded_by=v.recorded_by, track_points=stats[0],
        pk_min=stats[1], pk_max=stats[2], annotations=n_ann or 0, created_at=v.created_at,
    )


async def _read_limited(upload: UploadFile, limit: int) -> bytes:
    data = await upload.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "Trace GPS trop lourde")
    return data


def _store_track(db: Session, v: SurveyVideo, filename: str, data: bytes) -> int:
    try:
        points = parse_track(filename, data)
        offsets = offsets_for(points, v.started_at)
    except TrackFormatError as e:
        raise HTTPException(422, str(e))
    fill_speeds(points, offsets)
    db.execute(delete(SurveyTrackPoint).where(SurveyTrackPoint.video_id == v.id))
    db.add_all(
        SurveyTrackPoint(
            video_id=v.id,
            recorded_at=p.time,
            offset_ms=off,
            geom=from_shape(Point(p.lon, p.lat), srid=4326),
            speed_kmh=p.speed_kmh,
        )
        for p, off in zip(points, offsets)
    )
    db.flush()
    compute_track_pk(db, v.id, v.axis_id)
    return len(points)


@router.post("", response_model=SurveyVideoOut, status_code=201)
async def upload_video(
    axis_id: int = Form(...),
    direction: str = Form(..., pattern="^(forward|backward)$"),
    started_at: datetime = Form(..., description="Heure de la première image (ISO 8601, avec fuseau)"),
    video: UploadFile = File(...),
    track: UploadFile | None = File(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(require_roles(*STAFF)),
):
    if db.get(Axis, axis_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")
    if started_at.tzinfo is None:
        started_at = started_at.replace(tzinfo=timezone.utc)

    rel, size = await media.save_video(video, axis_id)
    try:
        v = SurveyVideo(
            axis_id=axis_id, direction=direction, video_url=rel,
            original_filename=(video.filename or "")[:255] or None,
            content_type=(video.content_type or "").split(";")[0] or None,
            size_bytes=size, started_at=started_at, recorded_by=user.id,
        )
        db.add(v)
        db.flush()
        if track is not None and track.filename:
            _store_track(db, v, track.filename, await _read_limited(track, MAX_TRACK_BYTES))
        db.commit()
    except BaseException:
        db.rollback()
        media.delete_file(rel)
        raise
    db.refresh(v)
    return _out(db, v)


@router.post("/{video_id}/track", response_model=SurveyVideoOut)
async def upload_track(
    video_id: uuid.UUID,
    track: UploadFile = File(...),
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    v = _get(db, video_id)
    _store_track(db, v, track.filename or "", await _read_limited(track, MAX_TRACK_BYTES))
    db.commit()
    return _out(db, v)


@router.get("", response_model=list[SurveyVideoOut])
def list_videos(
    axis_id: int = Query(...),
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    videos = db.scalars(
        select(SurveyVideo).where(SurveyVideo.axis_id == axis_id).order_by(SurveyVideo.started_at.desc())
    ).all()
    return [_out(db, v) for v in videos]


@router.get("/{video_id}", response_model=SurveyVideoDetail)
def get_video(
    video_id: uuid.UUID,
    request: Request,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    v = _get(db, video_id)
    pts = db.scalars(
        select(SurveyTrackPoint).where(SurveyTrackPoint.video_id == v.id).order_by(SurveyTrackPoint.offset_ms)
    ).all()
    track = []
    for p in pts:
        lon, lat = lonlat(p.geom)
        track.append(
            TrackPointOut(offset_ms=p.offset_ms, lon=lon, lat=lat, pk_m=p.pk_m,
                          distance_to_axis_m=p.distance_to_axis_m, speed_kmh=p.speed_kmh)
        )
    token = create_media_token(str(v.id))
    stream_url = str(request.url_for("stream_video", video_id=str(v.id))) + f"?token={token}"
    return SurveyVideoDetail(**_out(db, v).model_dump(), stream_url=stream_url, track=track)


@router.get("/{video_id}/stream", name="stream_video")
def stream_video(video_id: uuid.UUID, request: Request, token: str, db: Session = Depends(get_db)):
    """Lecture de la vidéo. Authentifiée par un jeton court passé dans l'URL (balise <video>)."""
    if not verify_media_token(token, str(video_id)):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Lien vidéo expiré ou invalide")
    v = _get(db, video_id)
    return media.range_response(request, media.resolve(v.video_url), v.content_type or "video/mp4")


@router.post("/{video_id}/resync", response_model=SurveyVideoOut)
def resync(
    video_id: uuid.UUID,
    body: ResyncIn,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    """Recalage : si la position affichée est en retard sur l'image de N ms, envoyer shift_ms = -N."""
    v = _get(db, video_id)
    v.started_at = v.started_at + timedelta(milliseconds=body.shift_ms)
    db.execute(
        text("UPDATE survey_track_points SET offset_ms = offset_ms - :s WHERE video_id = :id"),
        {"s": body.shift_ms, "id": v.id},
    )
    db.commit()
    return _out(db, v)


@router.put("/{video_id}/duration", response_model=SurveyVideoOut)
def set_duration(
    video_id: uuid.UUID,
    body: DurationIn,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    """Durée lue par le navigateur au chargement de la vidéo."""
    v = _get(db, video_id)
    v.duration_ms = max(0, body.duration_ms)
    db.commit()
    return _out(db, v)


@router.delete("/{video_id}", status_code=204)
def delete_video(
    video_id: uuid.UUID,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*REVIEWERS)),
):
    v = _get(db, video_id)
    # Les annotations restent, elles perdent seulement le lien vers la vidéo
    db.execute(
        text("UPDATE annotations SET survey_video_id = NULL, video_offset_ms = NULL WHERE survey_video_id = :id"),
        {"id": v.id},
    )
    rel = v.video_url
    db.delete(v)
    db.commit()
    media.delete_file(rel)
