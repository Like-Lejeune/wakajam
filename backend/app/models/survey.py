import uuid
from datetime import datetime

from geoalchemy2 import Geometry
from sqlalchemy import BigInteger, DateTime, Float, ForeignKey, Integer, String
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin


class SurveyVideo(Base, TimestampMixin):
    """Vidéo d'un relevé terrain, filmée avec le GPS, annotée ensuite depuis l'admin."""

    __tablename__ = "survey_videos"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    axis_id: Mapped[int] = mapped_column(ForeignKey("axes.id"), index=True)
    direction: Mapped[str] = mapped_column(String(10))  # forward | backward
    # Chemin relatif au dossier MEDIA_DIR
    video_url: Mapped[str] = mapped_column(String(500))
    original_filename: Mapped[str | None] = mapped_column(String(255))
    content_type: Mapped[str | None] = mapped_column(String(100))
    size_bytes: Mapped[int | None] = mapped_column(BigInteger)
    # Heure (UTC) de la première image : sert à caler la trace GPS sur la vidéo
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    duration_ms: Mapped[int | None] = mapped_column(Integer)
    recorded_by: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    assigned_to: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))


class SurveyTrackPoint(Base):
    """Position GPS synchronisée avec la vidéo (offset en ms depuis la première image)."""

    __tablename__ = "survey_track_points"

    id: Mapped[int] = mapped_column(primary_key=True)
    video_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("survey_videos.id", ondelete="CASCADE"), index=True
    )
    recorded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    offset_ms: Mapped[int] = mapped_column(Integer)
    geom = mapped_column(Geometry("POINT", srid=4326), nullable=False)
    pk_m: Mapped[float | None] = mapped_column(Float)
    distance_to_axis_m: Mapped[float | None] = mapped_column(Float)
    speed_kmh: Mapped[float | None] = mapped_column(Float)
