import hmac
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Header, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, require_roles
from app.core.security import create_access_token, hash_password, verify_password
from app.db.base import get_db
from app.models import User, VoicePreference
from app.models.enums import Role
from app.core.config import settings
from app.core.phone import InvalidPhone, normalize_phone, phone_variants
from app.services import phone_checks
from app.schemas.auth import (BipOut, BipSecretIn, BipStartIn, BipStateOut, GatewayCallIn, LoginIn,
                              PasswordResetIn, RegisterIn, TokenOut, UserCreate, UserOut)

router = APIRouter(tags=["auth"])


def _phone(raw: str) -> str:
    try:
        return normalize_phone(raw)
    except InvalidPhone as e:
        raise HTTPException(422, str(e)) from None


def _check_error(e: phone_checks.CheckError) -> HTTPException:
    return HTTPException(e.status, e.message)


def _bip_available() -> None:
    if not settings.bip_number and not settings.bip_simulation:
        raise HTTPException(503, "La vérification par bip n'est pas encore disponible sur ce serveur")


def _bip_out(check, secret: str) -> BipOut:
    return BipOut(check_id=check.id, secret=secret, phone=check.phone,
                  bip_number=settings.bip_number or "(simulation)", expires_in=settings.bip_ttl_minutes * 60,
                  simulation=settings.bip_simulation)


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


@router.post("/auth/register", response_model=TokenOut, status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)):
    """Création de compte libre, toujours avec le rôle conducteur. Les rôles de l'équipe
    (agent, superviseur, administrateur) ne sont donnés que par un administrateur."""
    if not body.accept_terms:
        raise HTTPException(422, "Acceptez les conditions d'utilisation pour créer un compte")
    phone = _phone(body.phone)
    if _find_user(db, phone):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro a déjà un compte : connectez-vous")
    now = datetime.now(timezone.utc)
    user = User(phone=phone, full_name=" ".join(body.full_name.split()), role=Role.conducteur,
                password_hash=hash_password(body.password), terms_accepted_at=now,
                terms_version=settings.terms_version)
    user.voice_preference = VoicePreference(enabled_categories=[])
    db.add(user)
    db.commit()
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.post("/me/phone/verify", response_model=BipOut, status_code=201)
def verify_my_phone(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """Vérifier son numéro : l'utilisateur bipe ensuite le numéro WakaJam depuis sa puce."""
    if user.phone_verified_at:
        raise HTTPException(409, "Votre numéro est déjà vérifié")
    _bip_available()
    try:
        check, secret = phone_checks.start(db, _phone(user.phone), "verification", user)
    except phone_checks.CheckError as e:
        raise _check_error(e) from None
    return _bip_out(check, secret)


@router.post("/auth/password/bip", response_model=BipOut, status_code=201)
def password_bip(body: BipStartIn, db: Session = Depends(get_db)):
    """Mot de passe oublié, étape 1. Même réponse que le numéro ait un compte ou non."""
    _bip_available()
    try:
        check, secret = phone_checks.start(db, _phone(body.phone), "mot_de_passe")
    except phone_checks.CheckError as e:
        raise _check_error(e) from None
    return _bip_out(check, secret)


@router.get("/auth/bip/{check_id}", response_model=BipStateOut)
def bip_state(check_id: uuid.UUID, secret: str, db: Session = Depends(get_db)):
    """L'application interroge ce point toutes les quelques secondes après avoir proposé le bip."""
    try:
        return BipStateOut(state=phone_checks.state(phone_checks.get(db, check_id, secret)))
    except phone_checks.CheckError as e:
        raise _check_error(e) from None


@router.post("/auth/bip/{check_id}/simulate", response_model=BipStateOut)
def bip_simulate(check_id: uuid.UUID, body: BipSecretIn, db: Session = Depends(get_db)):
    """Fait comme si le bip avait été reçu : tests et démonstration (BIP_SIMULATION) seulement."""
    if not settings.bip_simulation:
        raise HTTPException(404, "Indisponible")
    try:
        check = phone_checks.get(db, check_id, body.secret)
    except phone_checks.CheckError as e:
        raise _check_error(e) from None
    phone_checks.on_incoming_call(db, check.phone)
    db.refresh(check)
    return BipStateOut(state=phone_checks.state(check))


@router.post("/auth/password/reset", response_model=TokenOut)
def reset_password(body: PasswordResetIn, db: Session = Depends(get_db)):
    """Mot de passe oublié, étape 2 : après le bip, nouveau mot de passe ; connecte directement."""
    try:
        user = phone_checks.consume_for_reset(db, phone_checks.get(db, body.check_id, body.secret))
    except phone_checks.CheckError as e:
        raise _check_error(e) from None
    user.password_hash = hash_password(body.new_password)
    user.phone_verified_at = user.phone_verified_at or datetime.now(timezone.utc)
    db.commit()
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.post("/passerelle/appels", status_code=202)
def gateway_call(body: GatewayCallIn, db: Session = Depends(get_db),
                 x_passerelle_token: str = Header(default="")):
    """Appel reçu par la passerelle de bip (téléphone Android avec la puce du numéro WakaJam)."""
    if not settings.bip_gateway_token:
        raise HTTPException(503, "Passerelle non configurée")
    if not hmac.compare_digest(x_passerelle_token, settings.bip_gateway_token):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Passerelle inconnue")
    try:
        caller = normalize_phone(body.caller)
    except InvalidPhone:
        return {"confirmed": 0}  # numéro masqué ou illisible : ignoré
    return {"confirmed": phone_checks.on_incoming_call(db, caller)}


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
