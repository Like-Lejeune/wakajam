import uuid
from datetime import datetime

from pydantic import BaseModel


class TrackPointOut(BaseModel):
    offset_ms: int
    lon: float
    lat: float
    pk_m: float | None
    distance_to_axis_m: float | None
    speed_kmh: float | None


class SurveyVideoOut(BaseModel):
    id: uuid.UUID
    axis_id: int
    direction: str
    original_filename: str | None
    content_type: str | None
    size_bytes: int | None
    started_at: datetime
    duration_ms: int | None
    recorded_by: uuid.UUID | None
    track_points: int
    pk_min: float | None
    pk_max: float | None
    annotations: int
    created_at: datetime


class SurveyVideoDetail(SurveyVideoOut):
    stream_url: str
    track: list[TrackPointOut]


class ResyncIn(BaseModel):
    """Décale l'heure de la première image : la trace glisse d'autant par rapport à la vidéo."""

    shift_ms: int


class DurationIn(BaseModel):
    duration_ms: int
