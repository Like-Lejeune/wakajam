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


class CodeRequestIn(BaseModel):
    phone: str = PHONE_FIELD
    purpose: Literal["inscription", "mot_de_passe"] = "inscription"


class CodeRequestOut(BaseModel):
    phone: str  # numéro tel qu'il sera enregistré
    expires_in: int
    resend_in: int
    debug_code: str | None = None  # seulement si OTP_DEBUG est activé


class RegisterIn(BaseModel):
    """Inscription libre (rôle conducteur) : identification minimale.
    Nom, numéro prouvé par le code SMS, mot de passe, conditions acceptées."""

    phone: str = PHONE_FIELD
    full_name: str = Field(min_length=2, max_length=120)
    password: str = Field(min_length=8, max_length=128)
    code: str = Field(min_length=6, max_length=6, pattern=r"^[0-9]{6}$")
    accept_terms: bool


class PasswordResetIn(BaseModel):
    phone: str = PHONE_FIELD
    code: str = Field(min_length=6, max_length=6, pattern=r"^[0-9]{6}$")
    new_password: str = Field(min_length=8, max_length=128)


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    phone: str
    full_name: str | None
    role: Role
    is_active: bool
    phone_verified_at: datetime | None = None
