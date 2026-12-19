import uuid
from datetime import datetime

from geoalchemy2 import Geometry
from sqlalchemy import DateTime, Enum, Float, ForeignKey, Integer, SmallInteger, String, UniqueConstraint
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin
from app.models.enums import AnnotationCategory, ReportStatus


class Trip(Base, TimestampMixin):
    """Un passage sur un axe. L'identifiant est créé par le téléphone (envois rejouables)."""

    __tablename__ = "trips"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    axis_id: Mapped[int] = mapped_column(ForeignKey("axes.id"), index=True)
    direction: Mapped[str] = mapped_column(String(10))
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    processed: Mapped[bool] = mapped_column(default=False, index=True)


class TrackPoint(Base):
    """Mesure envoyée par le téléphone (en différé si pas de réseau)."""

    __tablename__ = "track_points"
    __table_args__ = (UniqueConstraint("trip_id", "recorded_at", name="uq_track_points_trip_time"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    trip_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    geom = mapped_column(Geometry("POINT", srid=4326), nullable=False)
    pk_m: Mapped[float | None] = mapped_column(Float)
    speed_kmh: Mapped[float | None] = mapped_column(Float)
    heading: Mapped[float | None] = mapped_column(Float)
    accuracy_m: Mapped[float | None] = mapped_column(Float)
    # Pic d'accélération (m/s², hors gravité) sur la seconde : chocs, nids-de-poule
    accel_z_peak: Mapped[float | None] = mapped_column(Float)
    # Décélération la plus forte sur la seconde (m/s², négative) : freinages
    accel_long_min: Mapped[float | None] = mapped_column(Float)


class Report(Base, TimestampMixin):
    """Signalement communautaire (en un geste ou à la voix), avec durée de vie."""

    __tablename__ = "reports"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    # Identifiant créé par le téléphone : un envoi rejoué ne crée pas de doublon
    client_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), unique=True)
    axis_id: Mapped[int] = mapped_column(ForeignKey("axes.id"), index=True)
    user_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    category: Mapped[AnnotationCategory] = mapped_column(
        Enum(AnnotationCategory, name="annotation_category", create_type=False)
    )
    label: Mapped[str | None] = mapped_column(String(60))  # ex. « accident », « camion en panne »
    geom = mapped_column(Geometry("POINT", srid=4326), nullable=False)
    pk_m: Mapped[float | None] = mapped_column(Float)
    status: Mapped[ReportStatus] = mapped_column(
        Enum(ReportStatus, name="report_status"), default=ReportStatus.actif, index=True
    )
    confirmations: Mapped[int] = mapped_column(SmallInteger, default=0)
    denials: Mapped[int] = mapped_column(SmallInteger, default=0)
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    trust_score: Mapped[float] = mapped_column(Float, default=0.5)
    confirmations_needed: Mapped[int] = mapped_column(Integer, default=2)


class ReportVote(Base):
    """Un vote par conducteur et par signalement (le dernier compte)."""

    __tablename__ = "report_votes"

    report_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("reports.id", ondelete="CASCADE"), primary_key=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    still_there: Mapped[bool]
    voted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
