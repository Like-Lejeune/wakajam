from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://route:route@localhost:5432/route"
    redis_url: str = "redis://localhost:6379/0"
    # UTM 32N : projection métrique adaptée à l'axe Yaoundé–Douala.
    # Pour les axes à l'est de 12°E (ex. Yaoundé–Bertoua), utiliser 32633.
    metric_srid: int = 32632
    segment_length_m: int = 200

    # Authentification (changer jwt_secret en production)
    jwt_secret: str = "change-me"
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 60 * 12
    cors_origins: list[str] = ["http://localhost:5173", "http://localhost:3000"]

    # Vidéos de relevé (stockage sur disque ; S3 plus tard)
    media_dir: str = "./media"
    max_video_mb: int = 4096
    media_token_minutes: int = 120


settings = Settings()
