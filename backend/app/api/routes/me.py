from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.base import get_db
from app.models import User, VoicePreference
from app.schemas.preferences import PreferencesIn, PreferencesOut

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
