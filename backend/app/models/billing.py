"""Organisations, offres, abonnements et paiements : le socle de toutes les sources de revenus."""

import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin
from app.models.enums import MemberRole, OrgType, PaymentStatus, PlanAudience, SubscriptionStatus


class Organization(Base, TimestampMixin):
    """Client professionnel : flotte, assureur, partenaire, institution ou intégrateur API."""

    __tablename__ = "organizations"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    type: Mapped[OrgType] = mapped_column(Enum(OrgType, name="org_type"))
    name: Mapped[str] = mapped_column(String(160))
    contact_phone: Mapped[str | None] = mapped_column(String(20))
    contact_email: Mapped[str | None] = mapped_column(String(160))
    tax_id: Mapped[str | None] = mapped_column(String(40))  # NIU, pour la facturation
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)


class OrganizationMember(Base, TimestampMixin):
    __tablename__ = "organization_members"
    __table_args__ = (UniqueConstraint("organization_id", "user_id"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    organization_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("organizations.id", ondelete="CASCADE"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    role: Mapped[MemberRole] = mapped_column(Enum(MemberRole, name="member_role"))


class Vehicle(Base, TimestampMixin):
    """Véhicule d'une flotte. L'abonnement flotte se compte en véhicules."""

    __tablename__ = "vehicles"
    __table_args__ = (UniqueConstraint("organization_id", "plate"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    organization_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("organizations.id", ondelete="CASCADE"), index=True
    )
    plate: Mapped[str] = mapped_column(String(20))
    label: Mapped[str | None] = mapped_column(String(80))  # ex. « Bus 12 – Yaoundé–Douala »
    driver_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"))
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)


class Plan(Base, TimestampMixin):
    """Offre commerciale. Les droits sont dans `features` (liste de Feature)."""

    __tablename__ = "plans"
    __table_args__ = (CheckConstraint("price_xaf >= 0"), CheckConstraint("period_days > 0"))

    id: Mapped[int] = mapped_column(primary_key=True)
    code: Mapped[str] = mapped_column(String(40), unique=True)  # ex. premium_mois
    name: Mapped[str] = mapped_column(String(80))
    audience: Mapped[PlanAudience] = mapped_column(Enum(PlanAudience, name="plan_audience"))
    # Pour une offre d'organisation : à quel type d'organisation elle s'adresse
    org_type: Mapped[str | None] = mapped_column(String(20))
    price_xaf: Mapped[int] = mapped_column(Integer)  # par période, et par unité si per_unit
    per_unit: Mapped[bool] = mapped_column(Boolean, default=False)  # ex. par véhicule
    unit_label: Mapped[str | None] = mapped_column(String(20))
    period_days: Mapped[int] = mapped_column(Integer)
    features: Mapped[list[str]] = mapped_column(JSONB, default=list)
    is_public: Mapped[bool] = mapped_column(Boolean, default=True)  # visible dans l'application
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)


class Subscription(Base, TimestampMixin):
    """Abonnement d'un particulier OU d'une organisation (jamais les deux)."""

    __tablename__ = "subscriptions"
    __table_args__ = (
        CheckConstraint("(user_id IS NULL) <> (organization_id IS NULL)", name="ck_subscription_owner"),
    )

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    plan_id: Mapped[int] = mapped_column(ForeignKey("plans.id"))
    user_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("users.id"), index=True)
    organization_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("organizations.id"), index=True)
    quantity: Mapped[int] = mapped_column(Integer, default=1)  # véhicules, sièges…
    status: Mapped[SubscriptionStatus] = mapped_column(
        Enum(SubscriptionStatus, name="subscription_status"), default=SubscriptionStatus.active
    )
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)


class Payment(Base, TimestampMixin):
    """Un paiement mobile money. Le montant est figé au moment de la demande."""

    __tablename__ = "payments"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    plan_id: Mapped[int] = mapped_column(ForeignKey("plans.id"))
    payer_user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id"))
    organization_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("organizations.id"))
    subscription_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("subscriptions.id"))
    quantity: Mapped[int] = mapped_column(Integer, default=1)
    amount_xaf: Mapped[int] = mapped_column(Integer)
    provider: Mapped[str] = mapped_column(String(20))  # mtn_momo | orange_money | simulation
    phone: Mapped[str] = mapped_column(String(20))
    status: Mapped[PaymentStatus] = mapped_column(
        Enum(PaymentStatus, name="payment_status"), default=PaymentStatus.en_attente, index=True
    )
    external_ref: Mapped[str | None] = mapped_column(String(80), unique=True)
    failure_reason: Mapped[str | None] = mapped_column(String(200))
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    raw: Mapped[dict] = mapped_column(JSONB, default=dict)  # dernière réponse du fournisseur
