"""Suppression d'un compte conducteur.

Effacé : nom, numéro, mot de passe, accords, trajets (avec leurs points GPS), votes, préférences,
vérifications de numéro, appartenance aux flottes.
Gardé, sans lien avec la personne : les signalements de dangers (utiles aux autres conducteurs).
Gardé pour la comptabilité : les paiements. Ils pointent vers une fiche vidée de son identité.
"""

import uuid
from datetime import datetime, timezone

from sqlalchemy import delete, select, update
from sqlalchemy.orm import Session

from app.core.phone import phone_variants
from app.models import (Organization, OrganizationMember, PhoneCheck, Report, ReportVote, Subscription, Trip, User,
                        Vehicle, VoicePreference)
from app.models.enums import MemberRole, SubscriptionStatus


def _leave_organizations(db: Session, user: User) -> None:
    rows = db.scalars(select(OrganizationMember).where(OrganizationMember.user_id == user.id)).all()
    for m in rows:
        if m.role == MemberRole.proprietaire:
            others = db.scalars(select(OrganizationMember).where(
                OrganizationMember.organization_id == m.organization_id, OrganizationMember.user_id != user.id)).all()
            if not any(o.role == MemberRole.proprietaire for o in others):
                heir = next((o for o in others if o.role == MemberRole.gestionnaire), None)
                if heir is not None:
                    heir.role = MemberRole.proprietaire
                else:  # plus personne pour gérer la flotte : elle est fermée
                    db.get(Organization, m.organization_id).is_active = False
        db.delete(m)
    db.execute(update(Vehicle).where(Vehicle.driver_id == user.id).values(driver_id=None))


def delete_account(db: Session, user: User) -> None:
    _leave_organizations(db, user)
    db.execute(delete(Trip).where(Trip.user_id == user.id))  # les points GPS partent en cascade
    db.execute(update(Report).where(Report.user_id == user.id).values(user_id=None))
    db.execute(delete(ReportVote).where(ReportVote.user_id == user.id))
    db.execute(delete(PhoneCheck).where(PhoneCheck.phone.in_(phone_variants(user.phone))))
    db.execute(delete(PhoneCheck).where(PhoneCheck.user_id == user.id))
    db.execute(delete(VoicePreference).where(VoicePreference.user_id == user.id))
    now = datetime.now(timezone.utc)
    db.execute(update(Subscription).where(Subscription.user_id == user.id, Subscription.ends_at > now)
               .values(status=SubscriptionStatus.annulee))
    user.phone = f"suppr-{uuid.uuid4().hex[:13]}"
    user.full_name = None
    user.password_hash = None
    user.is_active = False
    user.phone_verified_at = None
    user.terms_accepted_at = None
    user.terms_version = None
    user.consent_telemetry_at = None
    user.consent_score_sharing_at = None
