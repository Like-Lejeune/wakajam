"""Vérification des numéros par « bip ».

1. L'application demande une vérification : elle reçoit un identifiant, un secret et le numéro à biper.
2. L'utilisateur appelle ce numéro depuis la puce à vérifier ; la passerelle rejette l'appel (gratuit)
   et transmet le numéro appelant au serveur.
3. Le serveur confirme la vérification en attente pour ce numéro ; l'application, qui interroge
   l'état, voit la confirmation.

Le secret empêche quelqu'un d'autre d'utiliser une vérification qu'il n'a pas demandée.
Limite : un numéro appelant peut en théorie être usurpé ; ce contrôle vaut moins qu'un SMS,
d'où son usage réservé à ce qui le justifie (rejoindre une flotte, mot de passe oublié).
"""

import hashlib
import hmac
import secrets
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.phone import phone_variants
from app.models import PhoneCheck, User

PURPOSES = ("verification", "mot_de_passe")


class CheckError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _hash(secret: str) -> str:
    return hmac.new(settings.jwt_secret.encode(), secret.encode(), hashlib.sha256).hexdigest()


def start(db: Session, phone: str, purpose: str, user: User | None = None) -> tuple[PhoneCheck, str]:
    now = _now()
    recent = db.scalar(select(func.count()).select_from(PhoneCheck).where(
        PhoneCheck.phone == phone, PhoneCheck.created_at > now - timedelta(hours=1)))
    if recent >= settings.bip_max_per_hour:
        raise CheckError(429, "Trop de vérifications pour ce numéro : réessayez dans une heure")
    secret = secrets.token_urlsafe(24)
    check = PhoneCheck(phone=phone, purpose=purpose, user_id=user.id if user else None, secret_hash=_hash(secret),
                       created_at=now, expires_at=now + timedelta(minutes=settings.bip_ttl_minutes))
    db.add(check)
    db.commit()
    return check, secret


def get(db: Session, check_id: uuid.UUID, secret: str) -> PhoneCheck:
    check = db.get(PhoneCheck, check_id)
    if check is None or not hmac.compare_digest(check.secret_hash, _hash(secret or "")):
        raise CheckError(404, "Vérification introuvable")
    return check


def state(check: PhoneCheck) -> str:
    if check.consumed_at is not None:
        return "utilisee"
    if check.confirmed_at is not None:
        return "confirmee"
    if check.expires_at < _now():
        return "expiree"
    return "en_attente"


def on_incoming_call(db: Session, caller: str) -> int:
    """Appel reçu par la passerelle : confirme les vérifications en attente pour ce numéro."""
    now = _now()
    pending = db.scalars(select(PhoneCheck).where(
        PhoneCheck.phone == caller, PhoneCheck.confirmed_at.is_(None), PhoneCheck.consumed_at.is_(None),
        PhoneCheck.expires_at > now)).all()
    for check in pending:
        check.confirmed_at = now
        if check.purpose == "verification" and check.user_id:
            user = db.get(User, check.user_id)
            if user is not None:  # check.phone vient du numéro du compte
                user.phone_verified_at = user.phone_verified_at or now
                check.consumed_at = now
    db.commit()
    return len(pending)


def consume_for_reset(db: Session, check: PhoneCheck) -> User:
    if check.purpose != "mot_de_passe" or state(check) != "confirmee":
        raise CheckError(400, "Bipez d'abord le numéro WakaJam depuis votre téléphone")
    user = None
    for p in phone_variants(check.phone):
        user = db.scalar(select(User).where(User.phone == p))
        if user is not None:
            break
    if user is None or not user.is_active:
        raise CheckError(400, "Aucun compte actif avec ce numéro")
    check.consumed_at = _now()
    return user
