from pydantic import BaseModel, Field, field_validator

LonLat = tuple[float, float]


class AxisCreate(BaseModel):
    code: str = Field(min_length=2, max_length=30, examples=["YDE-DLA"])
    name: str = Field(examples=["Yaoundé–Douala"])
    # Tracé de l'axe en [longitude, latitude], du PK 0 vers la fin.
    coordinates: list[LonLat] = Field(min_length=2)
    segment_now: bool = True

    @field_validator("coordinates")
    @classmethod
    def check_coords(cls, v: list[LonLat]) -> list[LonLat]:
        for lon, lat in v:
            if not (-180 <= lon <= 180 and -90 <= lat <= 90):
                raise ValueError(f"Coordonnée invalide : {lon}, {lat}")
        return v


class AxisOut(BaseModel):
    id: int
    code: str
    name: str
    length_m: float | None
    package_version: int
    segment_count: int


class SegmentPatch(BaseModel):
    speed_limit_kmh: int | None = Field(default=None, ge=5, le=130)
    zone_type: str | None = None
