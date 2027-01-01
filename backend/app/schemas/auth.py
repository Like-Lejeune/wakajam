import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import Role


class LoginIn(BaseModel):
    phone: str
    password: str


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"


class UserCreate(BaseModel):
    phone: str = Field(min_length=6, max_length=20)
    full_name: str | None = None
    role: Role
    password: str = Field(min_length=8)


PHONE_FIELD = Field(min_length=8, max_length=24, pattern=r"^\+?[0-9 .\-()]+$")


class RegisterIn(BaseModel):
    """Inscription libre (rôle conducteur) : nom, numéro, mot de passe, conditions acceptées.
    Le numéro est vérifié plus tard, quand c'est utile (bip ou paiement mobile money)."""

    phone: str = PHONE_FIELD
    full_name: str = Field(min_length=2, max_length=120)
    password: str = Field(min_length=8, max_length=128)
    accept_terms: bool


class BipStartIn(BaseModel):
    phone: str = PHONE_FIELD


class BipOut(BaseModel):
    check_id: uuid.UUID
    secret: str  # à renvoyer pour suivre la vérification ; ne pas afficher
    phone: str  # numéro à partir duquel biper
    bip_number: str  # numéro WakaJam à biper
    expires_in: int
    simulation: bool = False


class BipStateOut(BaseModel):
    state: Literal["en_attente", "confirmee", "expiree", "utilisee"]


class BipSecretIn(BaseModel):
    secret: str


class PasswordResetIn(BaseModel):
    check_id: uuid.UUID
    secret: str
    new_password: str = Field(min_length=8, max_length=128)


class GatewayCallIn(BaseModel):
    """Appel reçu par la passerelle (numéro appelant tel que le téléphone l'affiche)."""

    caller: str = Field(min_length=6, max_length=32)
    received_at: datetime | None = None


class ProfileIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)


class AccountDeleteIn(BaseModel):
    password: str


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    phone: str
    full_name: str | None
    role: Role
    is_active: bool
    phone_verified_at: datetime | None = None
