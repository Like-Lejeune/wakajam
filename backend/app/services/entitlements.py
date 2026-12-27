"""Droits d'accès : ce que chaque compte peut utiliser, selon ses abonnements et ses organisations."""

import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Organization, OrganizationMember, Plan, Subscription, User
from app.models.enums import Feature, MemberRole, SubscriptionStatus

# Pour tout le monde, sans abonnement. Les alertes de sécurité n'en sortiront jamais.
FREE_FEATURES = {Feature.alertes_securite, Feature.signalements, Feature.hors_ligne_un_axe}

# Réservés aux propriétaires et gestionnaires d'une organisation (pas aux chauffeurs)
MANAGER_ONLY = {Feature.tableau_de_bord_flotte, Feature.suivi_en_direct, Feature.acces_api, Feature.rapports_donnees,
                Feature.lieux_partenaires}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def active_subscriptions_query(now: datetime):
    return select(Subscription, Plan).join(Plan, Plan.id == Subscription.plan_id).where(
        Subscription.status == SubscriptionStatus.active,
        Subscription.starts_at <= now,
        Subscription.ends_at > now,
    )


def user_entitlements(db: Session, user: User) -> dict:
    """Droits effectifs, avec leur origine (offre personnelle ou organisation)."""
    now = _now()
    features: set[str] = {f.value for f in FREE_FEATURES}
    sources: list[dict] = []

    for sub, plan in db.execute(active_subscriptions_query(now).where(Subscription.user_id == user.id)):
        features |= set(plan.features)
        sources.append({"plan": plan.code, "name": plan.name, "ends_at": sub.ends_at, "organization": None})

    memberships = db.execute(
        select(OrganizationMember, Organization)
        .join(Organization, Organization.id == OrganizationMember.organization_id)
        .where(OrganizationMember.user_id == user.id, Organization.is_active.is_(True))
    ).all()
    for member, org in memberships:
        for sub, plan in db.execute(active_subscriptions_query(now).where(Subscription.organization_id == org.id)):
            granted = set(plan.features)
            if member.role == MemberRole.chauffeur:
                granted -= {f.value for f in MANAGER_ONLY}
            features |= granted
            sources.append({"plan": plan.code, "name": plan.name, "ends_at": sub.ends_at,
                            "organization": {"id": str(org.id), "name": org.name, "role": member.role.value}})

    return {"features": sorted(features), "sources": sources}


def has_feature(db: Session, user: User, feature: Feature) -> bool:
    return feature.value in user_entitlements(db, user)["features"]


def activate(db: Session, *, plan: Plan, quantity: int, user_id: uuid.UUID | None,
             organization_id: uuid.UUID | None) -> Subscription:
    """Ajoute une période. Un abonnement actif à la même offre est prolongé au lieu d'être doublé."""
    now = _now()
    q = active_subscriptions_query(now).where(Subscription.plan_id == plan.id)
    q = q.where(Subscription.user_id == user_id) if user_id else q.where(Subscription.organization_id == organization_id)
    current = db.execute(q).first()
    period = timedelta(days=plan.period_days)
    if current is not None:
        sub = current[0]
        sub.ends_at = sub.ends_at + period
        sub.quantity = max(sub.quantity, quantity)
        return sub
    sub = Subscription(plan_id=plan.id, user_id=user_id, organization_id=organization_id, quantity=quantity,
                       status=SubscriptionStatus.active, starts_at=now, ends_at=now + period)
    db.add(sub)
    db.flush()
    return sub


def member_role(db: Session, user: User, organization_id: uuid.UUID) -> MemberRole | None:
    m = db.scalar(select(OrganizationMember).where(
        OrganizationMember.organization_id == organization_id, OrganizationMember.user_id == user.id))
    return m.role if m else None
