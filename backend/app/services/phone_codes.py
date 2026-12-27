"""Codes de vérification à 6 chiffres envoyés par SMS."""

import hashlib
import hmac
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import PhoneCode
from app.services.sms import get_sender

PURPOSES = ("inscription", "mot_de_passe")


class CodeError(Exception):
    def __init__(self, status: int, message: str, retry_after: int | None = None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.retry_after = retry_after


def _hash(phone: str, purpose: str, code: str) -> str:
    return hmac.new(settings.jwt_secret.encode(), f"{phone}|{purpose}|{code}".encode(), hashlib.sha256).hexdigest()


def _now() -> datetime:
    return datetime.now(timezone.utc)


def issue(db: Session, phone: str, purpose: str, *, send: bool = True) -> str:
    """Crée un code, l'envoie et le renvoie (pour le mode debug). Limite : un par minute, cinq par heure."""
    now = _now()
    last = db.scalar(select(PhoneCode).where(PhoneCode.phone == phone).order_by(PhoneCode.created_at.desc()).limit(1))
    if last is not None:
        wait = settings.otp_resend_seconds - int((now - last.created_at).total_seconds())
        if wait > 0:
            raise CodeError(429, f"Patientez {wait} s avant de demander un nouveau code", wait)
    recent = db.scalar(select(func.count()).select_from(PhoneCode).where(
        PhoneCode.phone == phone, PhoneCode.created_at > now - timedelta(hours=1)))
    if recent >= settings.otp_max_per_hour:
        raise CodeError(429, "Trop de codes demandés pour ce numéro : réessayez dans une heure", 3600)
    # Un nouveau code annule les précédents
    for old in db.scalars(select(PhoneCode).where(PhoneCode.phone == phone, PhoneCode.purpose == purpose,
                                                  PhoneCode.consumed_at.is_(None))):
        old.consumed_at = now
    code = f"{secrets.randbelow(1_000_000):06d}"
    db.add(PhoneCode(phone=phone, purpose=purpose, code_hash=_hash(phone, purpose, code), attempts=0,
                     created_at=now, expires_at=now + timedelta(minutes=settings.otp_ttl_minutes)))
    db.commit()
    if send:
        get_sender().send(phone, f"WakaJam : votre code est {code}. Il expire dans {settings.otp_ttl_minutes} min. "
                                 "Ne le donnez à personne.")
    return code


def check(db: Session, phone: str, purpose: str, code: str) -> None:
    """Vérifie et consomme le code ; lève CodeError sinon. À appeler dans la transaction qui crée le compte."""
    now = _now()
    pc = db.scalar(select(PhoneCode).where(PhoneCode.phone == phone, PhoneCode.purpose == purpose,
                                           PhoneCode.consumed_at.is_(None))
                   .order_by(PhoneCode.created_at.desc()).limit(1).with_for_update())
    if pc is None or pc.expires_at < now:
        raise CodeError(400, "Code expiré ou inexistant : demandez-en un nouveau")
    if pc.attempts >= settings.otp_max_attempts:
        raise CodeError(400, "Trop d'essais : demandez un nouveau code")
    pc.attempts += 1
    if not hmac.compare_digest(pc.code_hash, _hash(phone, purpose, (code or "").strip())):
        left = settings.otp_max_attempts - pc.attempts
        db.commit()
        raise CodeError(400, f"Code incorrect ({left} essai{'s' if left > 1 else ''} restant{'s' if left > 1 else ''})"
                        if left else "Code incorrect : demandez un nouveau code")
    pc.consumed_at = now
