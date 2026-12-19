from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import AnnotationCategory, DetailLevel


class PreferencesIn(BaseModel):
    profile: str = Field(default="voyageur", max_length=40)
    detail_level: DetailLevel = DetailLevel.standard
    enabled_categories: list[AnnotationCategory] = Field(default_factory=list)


class PreferencesOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    profile: str
    detail_level: DetailLevel
    enabled_categories: list[str]
