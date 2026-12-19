from geoalchemy2 import Geometry
from sqlalchemy import Float, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin


class Axis(Base, TimestampMixin):
    """Un axe de voyage, ex. Yaoundé–Douala. Le PK 0 est au point de départ du tracé."""

    __tablename__ = "axes"

    id: Mapped[int] = mapped_column(primary_key=True)
    code: Mapped[str] = mapped_column(String(30), unique=True)  # ex. "YDE-DLA"
    name: Mapped[str] = mapped_column(String(120))
    geom = mapped_column(Geometry("LINESTRING", srid=4326), nullable=False)
    length_m: Mapped[float | None] = mapped_column(Float)
    # Zones urbaines de départ et d'arrivée : l'app ne s'active qu'en dehors.
    start_city_geom = mapped_column(Geometry("POLYGON", srid=4326))
    end_city_geom = mapped_column(Geometry("POLYGON", srid=4326))
    package_version: Mapped[int] = mapped_column(Integer, default=0)

    segments: Mapped[list["Segment"]] = relationship(
        back_populates="axis", cascade="all, delete-orphan", order_by="Segment.index"
    )


class Segment(Base, TimestampMixin):
    """Tronçon d'environ 200 m d'un axe, repéré par ses points kilométriques."""

    __tablename__ = "segments"
    __table_args__ = (UniqueConstraint("axis_id", "index"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    axis_id: Mapped[int] = mapped_column(ForeignKey("axes.id", ondelete="CASCADE"), index=True)
    index: Mapped[int] = mapped_column(Integer)
    pk_start_m: Mapped[float] = mapped_column(Float)
    pk_end_m: Mapped[float] = mapped_column(Float)
    geom = mapped_column(Geometry("LINESTRING", srid=4326), nullable=False)

    # Attributs consolidés (calculés à partir des annotations validées)
    speed_limit_kmh: Mapped[int | None] = mapped_column(Integer)
    curvature: Mapped[float | None] = mapped_column(Float)  # degrés par 100 m
    usual_speed_kmh: Mapped[float | None] = mapped_column(Float)  # issue des traces GPS
    zone_type: Mapped[str | None] = mapped_column(String(30))

    axis: Mapped[Axis] = relationship(back_populates="segments")
