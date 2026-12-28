from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.base import get_db
from app.core.security import verify_password
from app.models import User, VoicePreference
from app.models.enums import Role
from app.schemas.auth import AccountDeleteIn, ProfileIn, UserOut
from app.schemas.preferences import PreferencesIn, PreferencesOut
from app.services.account import delete_account

router = APIRouter(prefix="/me", tags=["me"])


def _prefs(db: Session, user: User) -> VoicePreference:
    if user.voice_preference is None:
        user.voice_preference = VoicePreference(enabled_categories=[])
        db.flush()
    return user.voice_preference


@router.get("/preferences", response_model=PreferencesOut)
def get_preferences(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    prefs = _prefs(db, user)
    db.commit()
    return prefs


@router.put("/preferences", response_model=PreferencesOut)
def put_preferences(
    body: PreferencesIn,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    prefs = _prefs(db, user)
    prefs.profile = body.profile
    prefs.detail_level = body.detail_level
    # Dédoublonne en gardant l'ordre
    prefs.enabled_categories = list(dict.fromkeys(c.value for c in body.enabled_categories))
    db.commit()
    return prefs


@router.patch("", response_model=UserOut)
def update_profile(body: ProfileIn, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    name = " ".join(body.full_name.split())
    if len(name) < 2:
        raise HTTPException(422, "Indiquez votre nom et votre prénom")
    user.full_name = name
    db.commit()
    return user


@router.post("/delete", status_code=204)
def delete_my_account(body: AccountDeleteIn, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """Suppression définitive, confirmée par le mot de passe (exigée par Google Play)."""
    if user.role != Role.conducteur:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Compte de l'équipe WakaJam : demandez à un administrateur")
    if not verify_password(body.password, user.password_hash):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Mot de passe incorrect")
    delete_account(db, user)
    db.commit()
