import uuid
from datetime import datetime

from geoalchemy2 import Geometry
from sqlalchemy import DateTime, Enum, Float, ForeignKey, Integer, String, Text, func
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin
from app.models.enums import AnnotationCategory, AnnotationSource, AnnotationStatus


class Annotation(Base, TimestampMixin):
    """Élément de signalisation sur un axe : panneau, danger, zone, point utile."""

    __tablename__ = "annotations"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    axis_id: Mapped[int] = mapped_column(ForeignKey("axes.id", ondelete="CASCADE"), index=True)
    segment_id: Mapped[int | None] = mapped_column(ForeignKey("segments.id"), index=True)

    category: Mapped[AnnotationCategory] = mapped_column(
        Enum(AnnotationCategory, name="annotation_category")
    )
    # Position : point kilométrique de début (et de fin pour une zone)
    pk_m: Mapped[float] = mapped_column(Float, index=True)
    pk_end_m: Mapped[float | None] = mapped_column(Float)
    geom = mapped_column(Geometry("POINT", srid=4326), nullable=False)
    direction: Mapped[str] = mapped_column(String(10), default="both")  # forward | backward | both

    # Ex. {"limit_kmh": 60} ou {"side": "droite", "advised_kmh": 40}
    attributes: Mapped[dict] = mapped_column(JSONB, default=dict)
    voice_note: Mapped[str | None] = mapped_column(String(120))  # précision lue par le guide
    photo_url: Mapped[str | None] = mapped_column(String(500))
    survey_video_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("survey_videos.id"))
    video_offset_ms: Mapped[int | None] = mapped_column(Integer)

    source: Mapped[AnnotationSource] = mapped_column(
        Enum(AnnotationSource, name="annotation_source"), default=AnnotationSource.agent
    )
    status: Mapped[AnnotationStatus] = mapped_column(
        Enum(AnnotationStatus, name="annotation_status"), default=AnnotationStatus.brouillon, index=True
    )
    author_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    validator_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    validated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    review_comment: Mapped[str | None] = mapped_column(Text)
    version: Mapped[int] = mapped_column(Integer, default=1)


class AnnotationHistory(Base):
    """Chaque modification garde l'auteur, la date et l'ancienne valeur."""

    __tablename__ = "annotation_history"

    id: Mapped[int] = mapped_column(primary_key=True)
    annotation_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("annotations.id", ondelete="CASCADE"), index=True
    )
    version: Mapped[int] = mapped_column(Integer)
    changed_by: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    changed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    action: Mapped[str] = mapped_column(String(20))  # create | update | submit | validate | reject
    snapshot: Mapped[dict] = mapped_column(JSONB)
