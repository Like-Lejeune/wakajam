from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, require_roles
from app.core.security import create_access_token, hash_password, verify_password
from app.db.base import get_db
from app.models import User, VoicePreference
from app.models.enums import Role
from app.schemas.auth import LoginIn, RegisterIn, TokenOut, UserCreate, UserOut

router = APIRouter(tags=["auth"])


@router.post("/auth/login", response_model=TokenOut)
def login(body: LoginIn, db: Session = Depends(get_db)):
    user = db.scalar(select(User).where(User.phone == body.phone))
    if user is None or not user.is_active or not verify_password(body.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Identifiants incorrects")
    return TokenOut(access_token=create_access_token(str(user.id), user.role.value))


@router.post("/auth/register", response_model=TokenOut, status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)):
    """Création de compte libre, toujours avec le rôle conducteur. Les rôles de l'équipe
    (agent, superviseur, administrateur) ne sont donnés que par un administrateur."""
    phone = body.phone.replace(" ", "")
    if db.scalar(select(User).where(User.phone == phone)):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro a déjà un compte : connectez-vous")
    user = User(phone=phone, full_name=body.full_name.strip(), role=Role.conducteur,
                password_hash=hash_password(body.password))
    user.voice_preference = VoicePreference(enabled_categories=[])
    db.add(user)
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
    if db.scalar(select(User).where(User.phone == body.phone)):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ce numéro est déjà utilisé")
    user = User(
        phone=body.phone,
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
