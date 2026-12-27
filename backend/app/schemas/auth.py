import uuid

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


class RegisterIn(BaseModel):
    """Inscription libre : conducteur ou gestionnaire de flotte (rôle conducteur)."""

    phone: str = Field(min_length=8, max_length=20, pattern=r"^\+?[0-9 ]+$")
    full_name: str = Field(min_length=2, max_length=120)
    password: str = Field(min_length=8, max_length=128)


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    phone: str
    full_name: str | None
    role: Role
    is_active: bool
