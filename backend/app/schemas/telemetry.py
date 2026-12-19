import uuid
from datetime import datetime

from pydantic import BaseModel, Field

from app.models.enums import AnnotationCategory, ReportStatus


class TripIn(BaseModel):
    id: uuid.UUID  # créé par le téléphone
    axis_id: int
    direction: str = Field(pattern="^(forward|backward|unknown)$")
    started_at: datetime
    ended_at: datetime | None = None


class PointIn(BaseModel):
    t: datetime
    lon: float = Field(ge=-180, le=180)
    lat: float = Field(ge=-90, le=90)
    speed_kmh: float | None = Field(default=None, ge=0, le=300)
    heading: float | None = None
    accuracy_m: float | None = Field(default=None, ge=0)
    accel_peak: float | None = Field(default=None, ge=0, le=200)
    decel_min: float | None = Field(default=None, ge=-100, le=0)


class TelemetryBatchIn(BaseModel):
    trip: TripIn
    points: list[PointIn] = Field(max_length=2000)


class TelemetryBatchOut(BaseModel):
    trip_id: uuid.UUID
    received: int
    inserted: int


# Catégories qu'un conducteur peut signaler depuis la route
REPORTABLE = {
    AnnotationCategory.danger,
    AnnotationCategory.nid_de_poule,
    AnnotationCategory.chaussee_degradee,
    AnnotationCategory.autre,
}


class ReportIn(BaseModel):
    client_id: uuid.UUID
    axis_id: int
    category: AnnotationCategory
    label: str | None = Field(default=None, max_length=60)
    lon: float = Field(ge=-180, le=180)
    lat: float = Field(ge=-90, le=90)
    observed_at: datetime | None = None


class ReportOut(BaseModel):
    id: uuid.UUID
    axis_id: int
    category: AnnotationCategory
    label: str | None
    lon: float
    lat: float
    pk_m: float | None
    status: ReportStatus
    confirmations: int
    denials: int
    expires_at: datetime | None
    created_at: datetime
    merged: bool = False  # vrai si le signalement a rejoint un signalement existant


class VoteIn(BaseModel):
    still_there: bool
