import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import MemberRole, OrgType, PaymentStatus, PlanAudience


class PlanOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    code: str
    name: str
    audience: PlanAudience
    org_type: str | None
    price_xaf: int
    per_unit: bool
    unit_label: str | None
    period_days: int
    features: list[str]


class CheckoutIn(BaseModel):
    plan_code: str
    provider: str = Field(pattern="^(mtn_momo|orange_money|simulation)$")
    phone: str = Field(min_length=8, max_length=20)
    organization_id: uuid.UUID | None = None
    quantity: int = Field(default=1, ge=1, le=10000)


class PaymentOut(BaseModel):
    id: uuid.UUID
    plan_code: str
    provider: str
    amount_xaf: int
    quantity: int
    status: PaymentStatus
    failure_reason: str | None
    instructions: str | None = None
    subscription_ends_at: datetime | None = None
    created_at: datetime


class EntitlementsOut(BaseModel):
    features: list[str]
    sources: list[dict]


class ConsentsIn(BaseModel):
    telemetry: bool | None = None
    score_sharing: bool | None = None


class ConsentsOut(BaseModel):
    telemetry: bool
    telemetry_at: datetime | None
    score_sharing: bool
    score_sharing_at: datetime | None


class OrganizationIn(BaseModel):
    type: OrgType
    name: str = Field(min_length=2, max_length=160)
    contact_phone: str | None = None
    contact_email: str | None = None
    tax_id: str | None = None


class OrganizationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    type: OrgType
    name: str
    contact_phone: str | None
    contact_email: str | None
    is_active: bool


class MyOrganizationOut(OrganizationOut):
    role: MemberRole


class MemberIn(BaseModel):
    phone: str
    role: MemberRole = MemberRole.chauffeur


class MemberOut(BaseModel):
    user_id: uuid.UUID
    phone: str
    full_name: str | None
    role: MemberRole


class VehicleIn(BaseModel):
    plate: str = Field(min_length=3, max_length=20)
    label: str | None = Field(default=None, max_length=80)
    driver_phone: str | None = None


class VehicleOut(BaseModel):
    id: int
    plate: str
    label: str | None
    driver_id: uuid.UUID | None
    is_active: bool
