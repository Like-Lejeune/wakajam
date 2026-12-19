from fastapi import APIRouter, Depends, HTTPException, Response, status
from geoalchemy2.shape import from_shape, to_shape
from shapely.geometry import LineString, mapping
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import STAFF, get_current_user, require_roles
from app.db.base import get_db
from app.models import Axis, Segment, User
from app.models.enums import Role
from app.schemas.axis import AxisCreate, AxisOut, SegmentPatch
from app.services.package import build_package
from app.services.segmentation import segment_axis

router = APIRouter(prefix="/axes", tags=["axes"])


def _out(db: Session, axis: Axis) -> AxisOut:
    count = db.scalar(select(func.count()).select_from(Segment).where(Segment.axis_id == axis.id))
    return AxisOut(
        id=axis.id,
        code=axis.code,
        name=axis.name,
        length_m=axis.length_m,
        package_version=axis.package_version,
        segment_count=count or 0,
    )


def _get_axis(db: Session, axis_id: int) -> Axis:
    axis = db.get(Axis, axis_id)
    if axis is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Axe introuvable")
    return axis


@router.post("", response_model=AxisOut, status_code=201)
def create_axis(
    body: AxisCreate,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(Role.admin)),
):
    axis = Axis(
        code=body.code,
        name=body.name,
        geom=from_shape(LineString(body.coordinates), srid=4326),
        package_version=0,
    )
    db.add(axis)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, f"Le code {body.code} existe déjà")
    if body.segment_now:
        segment_axis(db, axis.id)
    db.commit()
    db.refresh(axis)
    return _out(db, axis)


@router.get("", response_model=list[AxisOut])
def list_axes(db: Session = Depends(get_db), _: User = Depends(get_current_user)):
    """Ouvert à tout compte connecté : l'application liste les axes à télécharger."""
    return [_out(db, a) for a in db.scalars(select(Axis).order_by(Axis.code)).all()]


@router.get("/{axis_id}/package")
def axis_package(
    axis_id: int,
    since_version: int | None = None,
    db: Session = Depends(get_db),
    _: User = Depends(get_current_user),
):
    """Paquet hors ligne de l'axe. Renvoie 304 si l'application a déjà la dernière version."""
    axis = _get_axis(db, axis_id)
    if since_version is not None and since_version == axis.package_version:
        return Response(status_code=status.HTTP_304_NOT_MODIFIED)
    return build_package(db, axis)


@router.get("/{axis_id}", response_model=AxisOut)
def get_axis(axis_id: int, db: Session = Depends(get_db), _: User = Depends(require_roles(*STAFF))):
    return _out(db, _get_axis(db, axis_id))


@router.get("/{axis_id}/geojson")
def axis_geojson(
    axis_id: int, db: Session = Depends(get_db), _: User = Depends(require_roles(*STAFF))
):
    axis = _get_axis(db, axis_id)
    return {
        "type": "Feature",
        "geometry": mapping(to_shape(axis.geom)),
        "properties": {"id": axis.id, "code": axis.code, "name": axis.name, "length_m": axis.length_m},
    }


@router.post("/{axis_id}/segment", response_model=AxisOut)
def resegment_axis(
    axis_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(Role.admin)),
):
    axis = _get_axis(db, axis_id)
    segment_axis(db, axis.id)
    db.commit()
    db.refresh(axis)
    return _out(db, axis)


@router.get("/{axis_id}/segments")
def list_segments(
    axis_id: int,
    pk_from: float | None = None,
    pk_to: float | None = None,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(*STAFF)),
):
    """Tronçons de l'axe en GeoJSON (FeatureCollection), filtrables par PK."""
    _get_axis(db, axis_id)
    q = select(Segment).where(Segment.axis_id == axis_id).order_by(Segment.index)
    if pk_from is not None:
        q = q.where(Segment.pk_end_m > pk_from)
    if pk_to is not None:
        q = q.where(Segment.pk_start_m < pk_to)
    features = [
        {
            "type": "Feature",
            "id": s.id,
            "geometry": mapping(to_shape(s.geom)),
            "properties": {
                "index": s.index,
                "pk_start_m": s.pk_start_m,
                "pk_end_m": s.pk_end_m,
                "speed_limit_kmh": s.speed_limit_kmh,
                "zone_type": s.zone_type,
                "usual_speed_kmh": s.usual_speed_kmh,
            },
        }
        for s in db.scalars(q).all()
    ]
    return {"type": "FeatureCollection", "features": features}


@router.patch("/{axis_id}/segments/{segment_id}")
def patch_segment(
    axis_id: int,
    segment_id: int,
    body: SegmentPatch,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(Role.admin, Role.superviseur)),
):
    seg = db.get(Segment, segment_id)
    if seg is None or seg.axis_id != axis_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Tronçon introuvable")
    for field, value in body.model_dump(exclude_unset=True).items():
        setattr(seg, field, value)
    db.commit()
    return {"id": seg.id, "speed_limit_kmh": seg.speed_limit_kmh, "zone_type": seg.zone_type}
