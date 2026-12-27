from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, require_roles
from app.core.security import create_access_token, hash_password, verify_password
from app.db.base import get_db
from app.models import User, VoicePreference
from app.models.enums import Role
from app.core.config import settings
from app.core.phone import InvalidPhone, normalize_phone, phone_variants
from app.services import phone_codes
from app.schemas.auth import (CodeRequestIn, CodeRequestOut, LoginIn, PasswordResetIn, RegisterIn, TokenOut,
                              UserCreate, UserOut)

router = APIRouter(tags=["auth"])


def _phone(raw: str) -> str:
    try:
        return normalize_phone(raw)
    except InvalidPhone as e:
        raise HTTPException(422, str(e)) from None


def _code_error(e: phone_codes.CodeError) -> HTTPException:
    headers = {"Retry-After": str(e.retry_after)} if e.retry_after else None
    return HTTPException(e.status, e.message, headers=headers)


def _find_user(db: Session, raw_phone: str) -> User | None:
    for p in phone_variants(raw_phone):
        u = db.scalar(select(User).where(User.phone == p))
        if u is not None:
            return u
    return None


@router.post("/auth/login", response_model=TokenOut)
def login(body: LoginIn, db: Session = Depends(get_db)):
    user = _find_user(db, body.phone)
    if user is None or not user.is_active or not verify_password(body.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Identifiants incorrects")
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.post("/auth/code", response_model=CodeRequestOut, status_code=202)
def request_code(body: CodeRequestIn, db: Session = Depends(get_db)):
    """Envoie un code par SMS pour prouver qu'on détient le numéro (inscription ou mot de passe oublié)."""
    phone = _phone(body.phone)
    exists = _find_user(db, phone) is not None
    if body.purpose == "inscription" and exists:
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro a déjà un compte : connectez-vous")
    code = None
    try:
        # Mot de passe oublié sur un numéro inconnu : même réponse, mais aucun SMS (pas d'indice sur les comptes)
        code = phone_codes.issue(db, phone, body.purpose, send=body.purpose == "inscription" or exists)
    except phone_codes.CodeError as e:
        raise _code_error(e) from None
    return CodeRequestOut(phone=phone, expires_in=settings.otp_ttl_minutes * 60, resend_in=settings.otp_resend_seconds,
                          debug_code=code if settings.otp_debug else None)


@router.post("/auth/register", response_model=TokenOut, status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)):
    """Création de compte libre, toujours avec le rôle conducteur. Les rôles de l'équipe
    (agent, superviseur, administrateur) ne sont donnés que par un administrateur."""
    if not body.accept_terms:
        raise HTTPException(422, "Acceptez les conditions d'utilisation pour créer un compte")
    phone = _phone(body.phone)
    if _find_user(db, phone):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro a déjà un compte : connectez-vous")
    try:
        phone_codes.check(db, phone, "inscription", body.code)
    except phone_codes.CodeError as e:
        raise _code_error(e) from None
    now = datetime.now(timezone.utc)
    user = User(phone=phone, full_name=" ".join(body.full_name.split()), role=Role.conducteur,
                password_hash=hash_password(body.password), phone_verified_at=now,
                terms_accepted_at=now, terms_version=settings.terms_version)
    user.voice_preference = VoicePreference(enabled_categories=[])
    db.add(user)
    db.commit()
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.post("/auth/password/reset", response_model=TokenOut)
def reset_password(body: PasswordResetIn, db: Session = Depends(get_db)):
    """Nouveau mot de passe avec le code reçu par SMS ; connecte directement."""
    user = _find_user(db, body.phone)
    if user is None or not user.is_active:
        raise HTTPException(400, "Code expiré ou inexistant : demandez-en un nouveau")
    try:
        phone_codes.check(db, user.phone, "mot_de_passe", body.code)
    except phone_codes.CodeError as e:
        raise _code_error(e) from None
    user.password_hash = hash_password(body.new_password)
    user.phone_verified_at = user.phone_verified_at or datetime.now(timezone.utc)
    db.commit()
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.get("/auth/me", response_model=UserOut)
def me(user: User = Depends(get_current_user)):
    return user


@router.post("/users", response_model=UserOut, status_code=201)
def create_user(
    body: UserCreate,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(Role.admin)),
):
    phone = _phone(body.phone)
    if _find_user(db, phone):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro est déjà utilisé")
    user = User(
        phone=phone,
        full_name=body.full_name,
        role=body.role,
        password_hash=hash_password(body.password),
    )
    user.voice_preference = VoicePreference(enabled_categories=[])
    db.add(user)
    db.commit()
    return user


@router.get("/users", response_model=list[UserOut])
def list_users(
    role: Role | None = None,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(Role.admin, Role.superviseur)),
):
    q = select(User).order_by(User.created_at)
    if role:
        q = q.where(User.role == role)
    return db.scalars(q).all()
