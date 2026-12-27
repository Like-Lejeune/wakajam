import uuid
from datetime import datetime

from sqlalchemy import Boolean, DateTime, Enum, ForeignKey, String
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin
from app.models.enums import DetailLevel, Role


class User(Base, TimestampMixin):
    __tablename__ = "users"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    phone: Mapped[str] = mapped_column(String(20), unique=True, index=True)
    full_name: Mapped[str | None] = mapped_column(String(120))
    role: Mapped[Role] = mapped_column(Enum(Role, name="role"), default=Role.conducteur)
    password_hash: Mapped[str | None] = mapped_column(String(255))  # agents et admins
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    language: Mapped[str] = mapped_column(String(5), default="fr")
    # Identification : conditions acceptées à l'inscription ; numéro vérifié plus tard (bip ou paiement MoMo)
    phone_verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    terms_accepted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    terms_version: Mapped[str | None] = mapped_column(String(20))

    # Consentements (horodatés ; None = pas donné ou retiré)
    # Trace des trajets sur les axes, pour améliorer la carte (données agrégées et anonymisées)
    consent_telemetry_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # Partage du score de conduite avec un assureur ou l'employeur (flotte), au cas par cas
    consent_score_sharing_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    voice_preference: Mapped["VoicePreference"] = relationship(
        back_populates="user", uselist=False, cascade="all, delete-orphan"
    )


class VoicePreference(Base, TimestampMixin):
    """Ce que le guide vocal lit pour cet utilisateur."""

    __tablename__ = "voice_preferences"

    user_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    profile: Mapped[str] = mapped_column(String(40), default="voyageur")
    detail_level: Mapped[DetailLevel] = mapped_column(
        Enum(DetailLevel, name="detail_level"), default=DetailLevel.standard
    )
    # Liste des AnnotationCategory activées. Les alertes de sécurité
    # (danger immédiat, gros excès de vitesse) restent lues quoi qu'il arrive.
    enabled_categories: Mapped[list[str]] = mapped_column(JSONB, default=list)

    user: Mapped[User] = relationship(back_populates="voice_preference")


class PhoneCheck(Base):
    """Vérification d'un numéro par un « bip » : l'utilisateur appelle le numéro WakaJam,
    la passerelle voit le numéro appelant et confirme. Gratuit pour l'utilisateur et pour WakaJam."""

    __tablename__ = "phone_checks"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    phone: Mapped[str] = mapped_column(String(20), index=True)
    purpose: Mapped[str] = mapped_column(String(20))  # verification | mot_de_passe
    user_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    secret_hash: Mapped[str] = mapped_column(String(64))  # empreinte du secret remis au demandeur
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    consumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
