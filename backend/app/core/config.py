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

    # Données : la trace d'un trajet n'est acceptée qu'avec le consentement du conducteur
    require_telemetry_consent: bool = True

    # Vérification du numéro par « bip » (appel non décroché vers le numéro WakaJam)
    bip_number: str = ""  # numéro affiché aux utilisateurs, celui de la puce de la passerelle
    bip_gateway_token: str = ""  # secret partagé avec l'application passerelle ; vide = passerelle coupée
    bip_ttl_minutes: int = 10
    bip_max_per_hour: int = 10
    # Permet de confirmer un bip sans appel (tests, démonstration) : jamais en production
    bip_simulation: bool = False
    terms_version: str = "2027-01"

    # Paiements mobile money
    # « simulation » valide les paiements sans argent réel : à désactiver en production.
    payments_simulation: bool = False
    public_api_url: str = "http://localhost:8000"  # pour les URL de rappel des fournisseurs
    # MTN MoMo (API Collection) — https://momodeveloper.mtn.com
    momo_base_url: str = "https://sandbox.momodeveloper.mtn.com"
    momo_target_environment: str = "sandbox"  # en production : mtncameroon
    momo_currency: str = "EUR"  # le bac à sable n'accepte que l'EUR ; production : XAF
    momo_subscription_key: str = ""
    momo_api_user: str = ""
    momo_api_key: str = ""


settings = Settings()
