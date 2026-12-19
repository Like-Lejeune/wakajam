import uuid
from datetime import datetime

from pydantic import BaseModel, Field

from app.models.enums import AnnotationCategory, AnnotationSource, AnnotationStatus


class AnnotationCreate(BaseModel):
    axis_id: int
    category: AnnotationCategory
    lon: float = Field(ge=-180, le=180)
    lat: float = Field(ge=-90, le=90)
    # Pour une zone (village, école…) : point de fin facultatif
    end_lon: float | None = Field(default=None, ge=-180, le=180)
    end_lat: float | None = Field(default=None, ge=-90, le=90)
    direction: str = Field(default="both", pattern="^(forward|backward|both)$")
    attributes: dict = Field(default_factory=dict, examples=[{"limit_kmh": 60}])
    voice_note: str | None = Field(default=None, max_length=120)
    photo_url: str | None = None
    survey_video_id: uuid.UUID | None = None
    video_offset_ms: int | None = None


class AnnotationUpdate(BaseModel):
    category: AnnotationCategory | None = None
    lon: float | None = Field(default=None, ge=-180, le=180)
    lat: float | None = Field(default=None, ge=-90, le=90)
    direction: str | None = Field(default=None, pattern="^(forward|backward|both)$")
    attributes: dict | None = None
    voice_note: str | None = Field(default=None, max_length=120)
    photo_url: str | None = None


class ReviewIn(BaseModel):
    comment: str | None = Field(default=None, max_length=1000)


class AnnotationOut(BaseModel):
    id: uuid.UUID
    axis_id: int
    segment_id: int | None
    category: AnnotationCategory
    lon: float
    lat: float
    pk_m: float
    pk_end_m: float | None
    direction: str
    attributes: dict
    voice_note: str | None
    photo_url: str | None
    survey_video_id: uuid.UUID | None
    video_offset_ms: int | None
    source: AnnotationSource
    status: AnnotationStatus
    author_id: uuid.UUID | None
    validator_id: uuid.UUID | None
    validated_at: datetime | None
    review_comment: str | None
    version: int
    created_at: datetime
    updated_at: datetime


class HistoryOut(BaseModel):
    version: int
    action: str
    changed_by: uuid.UUID | None
    changed_at: datetime
    snapshot: dict
