"""Organisations clientes : flottes (membres, véhicules), assureurs, partenaires, institutions."""

import re
import uuid
from collections import defaultdict
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.phone import phone_variants
from app.db.base import get_db
from app.models import Axis, Organization, OrganizationMember, Plan, Subscription, Trip, User, Vehicle
from app.models.enums import Feature, MemberRole, Role
from app.schemas.billing import (
    DriverReportOut,
    FleetOverviewOut,
    FleetReportOut,
    FleetSubscriptionOut,
    MemberIn,
    MemberOut,
    MyOrganizationOut,
    OrganizationIn,
    OrganizationOut,
    SpeedingSpotOut,
    VehicleIn,
    VehicleOut,
    VehicleUpdate,
)
from app.services import driving_score as ds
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


def _verified_user_by_phone(db: Session, phone: str) -> User:
    """Rejoindre une flotte demande un numéro vérifié (bip ou paiement), pour rattacher la bonne personne."""
    u = _user_by_phone(db, phone)
    if u.phone_verified_at is None:
        raise HTTPException(status.HTTP_409_CONFLICT,
                            f"{u.full_name or u.phone} doit d'abord vérifier son numéro dans l'application WakaJam "
                            "(Mon compte → Vérifier : un bip gratuit)")
    return u


def _user_by_phone(db: Session, phone: str) -> User:
    u = None
    for p in phone_variants(phone):
        u = db.scalar(select(User).where(User.phone == p))
        if u is not None:
            break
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
    target = _verified_user_by_phone(db, body.phone)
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
    if user_id != user.id:  # chacun peut quitter une flotte de lui-même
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
    for v in db.scalars(select(Vehicle).where(Vehicle.organization_id == org_id, Vehicle.driver_id == user_id)):
        v.driver_id = None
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
        driver = _verified_user_by_phone(db, body.driver_phone)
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


def _vehicle(db: Session, org_id: uuid.UUID, vehicle_id: int) -> Vehicle:
    v = db.get(Vehicle, vehicle_id)
    if v is None or v.organization_id != org_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Véhicule introuvable")
    return v


def _paid_vehicles(db: Session, org_id: uuid.UUID) -> tuple[int, tuple[Subscription, Plan] | None]:
    """Véhicules couverts par l'abonnement flotte en cours (le plus large), et cet abonnement."""
    subs = db.execute(ent.active_subscriptions_query(ent._now()).where(Subscription.organization_id == org_id)).all()
    fleet = [(s, p) for s, p in subs if p.per_unit and p.org_type == "flotte"]
    if not fleet:
        return 0, None
    best = max(fleet, key=lambda sp: (sp[0].quantity, sp[0].ends_at))
    return best[0].quantity, best


def _active_vehicles(db: Session, org_id: uuid.UUID) -> int:
    return db.scalar(select(func.count()).select_from(Vehicle).where(
        Vehicle.organization_id == org_id, Vehicle.is_active.is_(True)))


@router.patch("/{org_id}/vehicles/{vehicle_id}", response_model=VehicleOut)
def update_vehicle(org_id: uuid.UUID, vehicle_id: int, body: VehicleUpdate, db: Session = Depends(get_db),
                   user: User = Depends(get_current_user)):
    _require_manager(db, user, org_id)
    v = _vehicle(db, org_id, vehicle_id)
    data = body.model_dump(exclude_unset=True)
    if "label" in data:
        v.label = data["label"]
    if "driver_phone" in data:
        phone = (data["driver_phone"] or "").strip()
        if not phone:
            v.driver_id = None
        else:
            driver = _verified_user_by_phone(db, phone)
            if ent.member_role(db, driver, org_id) is None:
                db.add(OrganizationMember(organization_id=org_id, user_id=driver.id, role=MemberRole.chauffeur))
            v.driver_id = driver.id
    if data.get("is_active") is True and not v.is_active:
        paid, _ = _paid_vehicles(db, org_id)
        if _active_vehicles(db, org_id) >= paid:
            raise HTTPException(status.HTTP_402_PAYMENT_REQUIRED,
                                f"Votre abonnement couvre {paid} véhicule(s) : ajoutez des véhicules à l'abonnement")
        v.is_active = True
    elif data.get("is_active") is False:
        v.is_active = False
    db.commit()
    return _vehicle_out(v)


@router.delete("/{org_id}/vehicles/{vehicle_id}", status_code=204)
def delete_vehicle(org_id: uuid.UUID, vehicle_id: int, db: Session = Depends(get_db),
                   user: User = Depends(get_current_user)):
    _require_manager(db, user, org_id)
    db.delete(_vehicle(db, org_id, vehicle_id))
    db.commit()


@router.get("/{org_id}/overview", response_model=FleetOverviewOut)
def overview(org_id: uuid.UUID, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """Résumé pour l'accueil de l'espace flotte : abonnement, véhicules payés et utilisés, chauffeurs."""
    org = _org(db, org_id)
    _require_manager(db, user, org_id)
    paid, best = _paid_vehicles(db, org_id)
    sub = None
    if best is not None:
        s, p = best
        sub = FleetSubscriptionOut(plan_code=p.code, plan_name=p.name, quantity=s.quantity, ends_at=s.ends_at,
                                   features=list(p.features))
    drivers = db.scalar(select(func.count()).select_from(OrganizationMember).where(
        OrganizationMember.organization_id == org_id, OrganizationMember.role == MemberRole.chauffeur))
    role = ent.member_role(db, user, org_id) or MemberRole.proprietaire  # un administrateur voit tout
    return FleetOverviewOut(organization=org, role=role, subscription=sub, paid_vehicles=paid,
                            active_vehicles=_active_vehicles(db, org_id), drivers=drivers)


def _month_bounds(month: str) -> tuple[datetime, datetime]:
    m = re.fullmatch(r"(\d{4})-(\d{2})", month)
    if not m or not 1 <= int(m.group(2)) <= 12:
        raise HTTPException(422, "Mois attendu au format AAAA-MM")
    y, mo = int(m.group(1)), int(m.group(2))
    start = datetime(y, mo, 1, tzinfo=timezone.utc)
    end = datetime(y + (mo == 12), mo % 12 + 1, 1, tzinfo=timezone.utc)
    return start, end


@router.get("/{org_id}/report", response_model=FleetReportOut)
def fleet_report(org_id: uuid.UUID, month: str = Query(..., description="AAAA-MM"), db: Session = Depends(get_db),
                 user: User = Depends(get_current_user)):
    """Rapport mensuel par chauffeur : trajets, distance, score, excès de vitesse, freinages.

    Les chiffres d'un chauffeur ne sont montrés que s'il a accepté de partager son score
    (consentement « partage du score » dans l'application). Les tronçons où la flotte
    dépasse le plus souvent la limite n'utilisent que les trajets de ces chauffeurs.
    """
    _org(db, org_id)
    _require_manager(db, user, org_id)
    if user.role != Role.admin:
        _, best = _paid_vehicles(db, org_id)
        if best is None or Feature.tableau_de_bord_flotte.value not in best[1].features:
            raise HTTPException(status.HTTP_402_PAYMENT_REQUIRED, "Le rapport fait partie de l'abonnement flotte")
    start, end = _month_bounds(month)

    plates: dict[uuid.UUID, list[str]] = defaultdict(list)
    for v in db.scalars(select(Vehicle).where(Vehicle.organization_id == org_id, Vehicle.driver_id.is_not(None))):
        plates[v.driver_id].append(v.plate)
    driver_ids = set(plates) | set(db.scalars(select(OrganizationMember.user_id).where(
        OrganizationMember.organization_id == org_id, OrganizationMember.role == MemberRole.chauffeur)))
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_(driver_ids)))} if driver_ids else {}

    resolvers: dict[int, ds.LimitResolver] = {}
    # Excès par axe : (km de début, km de fin, chauffeur), fusionnés ensuite en tronçons contigus
    spot_raw: dict[int, list[tuple[int, int, object]]] = defaultdict(list)
    rows: list[DriverReportOut] = []
    all_scores: list[ds.TripScore] = []
    total_trips = 0
    total_km = 0.0

    for uid in sorted(users, key=lambda i: (users[i].full_name or users[i].phone)):
        u = users[uid]
        shared = u.consent_score_sharing_at is not None
        row = DriverReportOut(user_id=u.id, full_name=u.full_name, phone=u.phone,
                              vehicles=sorted(plates.get(uid, [])), shared=shared)
        if shared:
            trips = db.scalars(select(Trip).where(Trip.user_id == uid, Trip.started_at >= start,
                                                  Trip.started_at < end).order_by(Trip.started_at)).all()
            scores = []
            for t in trips:
                lim = resolvers.setdefault(t.axis_id, ds.LimitResolver(db, t.axis_id))
                sc = ds.score_trip(db, t, lim)
                scores.append(sc)
                for e in sc.episodes:
                    a, b = sorted((int(e.pk_start_m // 1000), int(e.pk_end_m // 1000)))
                    spot_raw[t.axis_id].append((a, b + 1, uid))
            dist = sum(s.distance_km for s in scores)
            dur = sum(s.duration_s for s in scores)
            over = sum(s.over_s for s in scores)
            row.trips = len(trips)
            row.distance_km = round(dist, 1)
            row.driving_hours = round(dur / 3600, 1)
            row.score = ds.combine(scores)
            row.speeding_episodes = sum(len(s.episodes) for s in scores)
            row.over_speed_pct = round(100 * over / dur, 1) if dur else 0.0
            row.harsh_brakes = sum(s.harsh_brakes for s in scores)
            all_scores += scores
            total_trips += len(trips)
            total_km += dist
        rows.append(row)

    axis_names = {a.id: a.name for a in db.scalars(select(Axis).where(
        Axis.id.in_(set(spot_raw))))} if spot_raw else {}
    stretches = []
    for axis_id, items in spot_raw.items():
        cur = None  # [début, fin, nombre d'excès, chauffeurs]
        for a, b, uid in sorted(items, key=lambda x: x[0]):
            if cur and a <= cur[1]:  # chevauche ou touche le tronçon en cours
                cur[1] = max(cur[1], b)
                cur[2] += 1
                cur[3].add(uid)
            else:
                if cur:
                    stretches.append((axis_id, *cur))
                cur = [a, b, 1, {uid}]
        if cur:
            stretches.append((axis_id, *cur))
    stretches.sort(key=lambda s: (-s[3], -len(s[4]), s[1]))
    spots = [SpeedingSpotOut(axis_id=a, axis_name=axis_names.get(a, str(a)), pk_start_km=start, pk_end_km=end,
                             episodes=n, drivers=len(uids))
             for a, start, end, n, uids in stretches[:10]]
    return FleetReportOut(month=month, drivers=rows, spots=spots, fleet_score=ds.combine(all_scores),
                          total_distance_km=round(total_km, 1), total_trips=total_trips)
