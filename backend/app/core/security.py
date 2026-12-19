from datetime import datetime, timedelta, timezone

import bcrypt
import jwt

from app.core.config import settings


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode(), bcrypt.gensalt()).decode()


def verify_password(password: str, password_hash: str | None) -> bool:
    if not password_hash:
        return False
    return bcrypt.checkpw(password.encode(), password_hash.encode())


def create_access_token(user_id: str, role: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": user_id,
        "role": role,
        "iat": now,
        "exp": now + timedelta(minutes=settings.access_token_minutes),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_access_token(token: str) -> dict:
    payload = jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    if payload.get("scope") == "media":
        raise jwt.InvalidTokenError("Jeton de lecture vidéo non valable pour l'API")
    return payload


def create_media_token(video_id: str) -> str:
    """Jeton court, limité à la lecture d'une vidéo (la balise <video> ne peut pas envoyer d'en-tête)."""
    now = datetime.now(timezone.utc)
    payload = {
        "sub": video_id,
        "scope": "media",
        "iat": now,
        "exp": now + timedelta(minutes=settings.media_token_minutes),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def verify_media_token(token: str, video_id: str) -> bool:
    try:
        payload = jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    except jwt.PyJWTError:
        return False
    return payload.get("scope") == "media" and payload.get("sub") == video_id
