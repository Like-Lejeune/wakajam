"""Organisations clientes : flottes (membres, véhicules), assureurs, partenaires, institutions."""

import uuid

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.base import get_db
from app.models import Organization, OrganizationMember, Subscription, User, Vehicle
from app.models.enums import MemberRole, Role
from app.schemas.billing import (
    MemberIn,
    MemberOut,
    MyOrganizationOut,
    OrganizationIn,
    OrganizationOut,
    VehicleIn,
    VehicleOut,
)
from app.services import entitlements as ent

router = APIRouter(prefix="/organizations", tags=["organizations"])

MANAGERS = (MemberRole.proprietaire, MemberRole.gestionnaire)


def _org(db: Session, org_id: uuid.UUID) -> Organization:
    org = db.get(Organization, org_id)
    if org is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Organisation introuvable")
    return org


def _require_manager(db: Session, user: User, org_id: uuid.UUID) -> None:
    if user.role == Role.admin:
        return
    if ent.member_role(db, user, org_id) not in MANAGERS:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Réservé au propriétaire ou au gestionnaire")


def _user_by_phone(db: Session, phone: str) -> User:
    u = db.scalar(select(User).where(User.phone == phone))
    if u is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Aucun compte WakaJam avec ce numéro")
    return u


@router.post("", response_model=OrganizationOut, status_code=201)
def create_organization(body: OrganizationIn, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """Toute personne peut créer son organisation ; elle en devient propriétaire."""
    org = Organization(**body.model_dump())
    db.add(org)
    db.flush()
    db.add(OrganizationMember(organization_id=org.id, user_id=user.id, role=MemberRole.proprietaire))
    db.commit()
    return org


@router.get("/mine", response_model=list[MyOrganizationOut])
def my_organizations(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    rows = db.execute(
        select(Organization, OrganizationMember.role)
        .join(OrganizationMember, OrganizationMember.organization_id == Organization.id)
        .where(OrganizationMember.user_id == user.id)
        .order_by(Organization.name)
    ).all()
    return [MyOrganizationOut(**OrganizationOut.model_validate(o).model_dump(), role=r) for o, r in rows]


@router.get("/{org_id}/members", response_model=list[MemberOut])
def list_members(org_id: uuid.UUID, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    _org(db, org_id)
    _require_manager(db, user, org_id)
    rows = db.execute(
        select(OrganizationMember, User).join(User, User.id == OrganizationMember.user_id)
        .where(OrganizationMember.organization_id == org_id).order_by(User.full_name)
    ).all()
    return [MemberOut(user_id=u.id, phone=u.phone, full_name=u.full_name, role=m.role) for m, u in rows]


@router.post("/{org_id}/members", response_model=MemberOut, status_code=201)
def add_member(org_id: uuid.UUID, body: MemberIn, db: Session = Depends(get_db),
               user: User = Depends(get_current_user)):
    _org(db, org_id)
    _require_manager(db, user, org_id)
    if body.role == MemberRole.proprietaire and ent.member_role(db, user, org_id) != MemberRole.proprietaire \
            and user.role != Role.admin:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Seul le propriétaire peut nommer un autre propriétaire")
    target = _user_by_phone(db, body.phone)
    db.add(OrganizationMember(organization_id=org_id, user_id=target.id, role=body.role))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "Déjà membre de cette organisation")
    return MemberOut(user_id=target.id, phone=target.phone, full_name=target.full_name, role=body.role)


@router.delete("/{org_id}/members/{user_id}", status_code=204)
def remove_member(org_id: uuid.UUID, user_id: uuid.UUID, db: Session = Depends(get_db),
                  user: User = Depends(get_current_user)):
    _require_manager(db, user, org_id)
    m = db.scalar(select(OrganizationMember).where(
        OrganizationMember.organization_id == org_id, OrganizationMember.user_id == user_id))
    if m is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Membre introuvable")
    if m.role == MemberRole.proprietaire:
        owners = db.scalar(select(func.count()).select_from(OrganizationMember).where(
            OrganizationMember.organization_id == org_id, OrganizationMember.role == MemberRole.proprietaire))
        if owners <= 1:
            raise HTTPException(status.HTTP_409_CONFLICT, "L'organisation doit garder au moins un propriétaire")
    db.delete(m)
    db.commit()


def _vehicle_out(v: Vehicle) -> VehicleOut:
    return VehicleOut(id=v.id, plate=v.plate, label=v.label, driver_id=v.driver_id, is_active=v.is_active)


@router.get("/{org_id}/vehicles", response_model=list[VehicleOut])
def list_vehicles(org_id: uuid.UUID, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    _require_manager(db, user, org_id)
    return [_vehicle_out(v) for v in db.scalars(
        select(Vehicle).where(Vehicle.organization_id == org_id).order_by(Vehicle.plate))]


@router.post("/{org_id}/vehicles", response_model=VehicleOut, status_code=201)
def add_vehicle(org_id: uuid.UUID, body: VehicleIn, db: Session = Depends(get_db),
                user: User = Depends(get_current_user)):
    _org(db, org_id)
    _require_manager(db, user, org_id)

    # Le nombre de véhicules actifs ne dépasse pas celui payé dans l'abonnement flotte en cours
    subs = db.execute(ent.active_subscriptions_query(ent._now()).where(Subscription.organization_id == org_id)).all()
    paid = max((s.quantity for s, p in subs if p.per_unit and p.org_type == "flotte"), default=0)
    count = db.scalar(select(func.count()).select_from(Vehicle).where(
        Vehicle.organization_id == org_id, Vehicle.is_active.is_(True)))
    if count >= paid:
        raise HTTPException(status.HTTP_402_PAYMENT_REQUIRED,
                            f"Votre abonnement couvre {paid} véhicule(s) : ajoutez des véhicules à l'abonnement")

    driver_id = None
    if body.driver_phone:
        driver = _user_by_phone(db, body.driver_phone)
        if ent.member_role(db, driver, org_id) is None:
            db.add(OrganizationMember(organization_id=org_id, user_id=driver.id, role=MemberRole.chauffeur))
        driver_id = driver.id
    v = Vehicle(organization_id=org_id, plate=body.plate.strip().upper(), label=body.label, driver_id=driver_id)
    db.add(v)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "Cette immatriculation existe déjà dans la flotte")
    return _vehicle_out(v)
