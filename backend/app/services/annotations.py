"""Règles du circuit de validation et historique des annotations."""

from fastapi import HTTPException, status
from sqlalchemy import update
from sqlalchemy.orm import Session

from app.models import Annotation, AnnotationHistory, Axis, User
from app.models.enums import AnnotationStatus, Role
from app.services.geo import lonlat

EDITABLE_BY_AUTHOR = {AnnotationStatus.brouillon, AnnotationStatus.rejetee}
REVIEWABLE = {AnnotationStatus.soumise, AnnotationStatus.a_verifier}


def snapshot(a: Annotation) -> dict:
    lon, lat = lonlat(a.geom)
    return {
        "category": a.category.value,
        "lon": lon,
        "lat": lat,
        "pk_m": a.pk_m,
        "pk_end_m": a.pk_end_m,
        "direction": a.direction,
        "attributes": a.attributes,
        "voice_note": a.voice_note,
        "photo_url": a.photo_url,
        "status": a.status.value,
        "review_comment": a.review_comment,
    }


def record(db: Session, a: Annotation, user: User, action: str) -> None:
    db.add(
        AnnotationHistory(
            annotation_id=a.id,
            version=a.version,
            changed_by=user.id,
            action=action,
            snapshot=snapshot(a),
        )
    )


def ensure_can_edit(a: Annotation, user: User) -> None:
    if user.role in (Role.admin, Role.superviseur):
        return
    if a.author_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Seul l'auteur peut modifier cette annotation")
    if a.status not in EDITABLE_BY_AUTHOR:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"Annotation non modifiable par l'agent au statut « {a.status.value} »",
        )


def ensure_status(a: Annotation, allowed: set[AnnotationStatus], action: str) -> None:
    if a.status not in allowed:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"Impossible de {action} une annotation au statut « {a.status.value} »",
        )


def bump_package(db: Session, axis_id: int) -> None:
    """Les données publiées ont changé : le paquet hors ligne de l'axe doit être régénéré."""
    db.execute(
        update(Axis).where(Axis.id == axis_id).values(package_version=Axis.package_version + 1)
    )
