"""Offres, achat par mobile money, droits et consentements."""

import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.phone import InvalidPhone, normalize_phone, phone_variants
from app.api.deps import get_current_user
from app.db.base import get_db
from app.models import Payment, Plan, Subscription, User
from app.models.enums import MemberRole, PaymentStatus, PlanAudience
from app.schemas.billing import (
    CheckoutIn,
    ConsentsIn,
    ConsentsOut,
    EntitlementsOut,
    PaymentOut,
    PlanOut,
    QuoteOut,
)
from app.services import pricing
from app.services import entitlements as ent
from app.services.payments import PaymentProviderError, ProviderNotAvailable, available_providers, get_provider

router = APIRouter(tags=["billing"])


@router.get("/plans", response_model=list[PlanOut])
def list_plans(audience: PlanAudience | None = None, db: Session = Depends(get_db)):
    """Offres publiques (sans connexion : affichées dans l'application et sur le site)."""
    q = select(Plan).where(Plan.is_active.is_(True), Plan.is_public.is_(True)).order_by(Plan.price_xaf)
    if audience:
        q = q.where(Plan.audience == audience)
    return db.scalars(q).all()


@router.get("/plans/{code}/quote", response_model=QuoteOut)
def quote(code: str, quantity: int = Query(default=1, ge=1, le=10000), db: Session = Depends(get_db)):
    """Montant d'un achat avant paiement (remise de volume comprise)."""
    plan = db.scalar(select(Plan).where(Plan.code == code, Plan.is_active.is_(True)))
    if plan is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Offre introuvable")
    qty = quantity if plan.per_unit else 1
    return QuoteOut(plan_code=plan.code, quantity=qty, unit_price_xaf=plan.price_xaf,
                    discount_percent=pricing.discount_percent(plan, qty), amount_xaf=pricing.amount_xaf(plan, qty))


@router.get("/billing/providers", response_model=list[str])
def providers():
    """Moyens de paiement ouverts. Liste vide : l'application n'affiche pas l'achat."""
    return available_providers()


@router.get("/me/entitlements", response_model=EntitlementsOut)
def my_entitlements(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    return ent.user_entitlements(db, user)


@router.get("/me/consents", response_model=ConsentsOut)
def get_consents(user: User = Depends(get_current_user)):
    return _consents(user)


@router.put("/me/consents", response_model=ConsentsOut)
def put_consents(body: ConsentsIn, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    now = datetime.now(timezone.utc)
    if body.telemetry is not None:
        user.consent_telemetry_at = now if body.telemetry else None
    if body.score_sharing is not None:
        user.consent_score_sharing_at = now if body.score_sharing else None
    db.commit()
    return _consents(user)


def _consents(user: User) -> ConsentsOut:
    return ConsentsOut(
        telemetry=user.consent_telemetry_at is not None, telemetry_at=user.consent_telemetry_at,
        score_sharing=user.consent_score_sharing_at is not None, score_sharing_at=user.consent_score_sharing_at,
    )


def _payment_out(db: Session, p: Payment, instructions: str | None = None) -> PaymentOut:
    plan = db.get(Plan, p.plan_id)
    sub = db.get(Subscription, p.subscription_id) if p.subscription_id else None
    return PaymentOut(
        id=p.id, plan_code=plan.code, provider=p.provider, amount_xaf=p.amount_xaf, quantity=p.quantity,
        status=p.status, failure_reason=p.failure_reason, instructions=instructions,
        subscription_ends_at=sub.ends_at if sub else None, created_at=p.created_at,
    )


@router.post("/billing/checkout", response_model=PaymentOut, status_code=201)
def checkout(body: CheckoutIn, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """Lance un paiement mobile money. Le téléphone du payeur reçoit la demande à valider."""
    plan = db.scalar(select(Plan).where(Plan.code == body.plan_code, Plan.is_active.is_(True)))
    if plan is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Offre introuvable")

    if plan.audience == PlanAudience.organisation:
        if body.organization_id is None:
            raise HTTPException(422, "Cette offre s'achète pour une organisation")
        role = ent.member_role(db, user, body.organization_id)
        if role not in (MemberRole.proprietaire, MemberRole.gestionnaire):
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Réservé au propriétaire ou au gestionnaire de l'organisation")
    elif body.organization_id is not None:
        raise HTTPException(422, "Cette offre est personnelle")

    quantity = body.quantity if plan.per_unit else 1
    try:
        provider = get_provider(body.provider)
    except ProviderNotAvailable as e:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(e))

    p = Payment(
        plan_id=plan.id, payer_user_id=user.id, organization_id=body.organization_id, quantity=quantity,
        amount_xaf=pricing.amount_xaf(plan, quantity), provider=body.provider, phone=body.phone,
        status=PaymentStatus.en_attente,
    )
    db.add(p)
    db.flush()
    try:
        res = provider.request_payment(amount_xaf=p.amount_xaf, phone=p.phone, payment_id=str(p.id),
                                       label=f"WakaJam {plan.name}")
    except PaymentProviderError as e:
        db.rollback()
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(e))
    p.external_ref = res.external_ref
    p.raw = res.raw or {}
    db.commit()
    return _payment_out(db, p, provider.instructions)


def _verify_payer_phone(db: Session, p: Payment) -> None:
    """Un paiement mobile money validé depuis le numéro du compte prouve qu'on détient ce numéro."""
    payer = db.get(User, p.payer_user_id)
    if payer is None or payer.phone_verified_at:
        return
    try:
        same = normalize_phone(p.phone) in phone_variants(payer.phone)
    except InvalidPhone:
        same = False
    if same:
        payer.phone_verified_at = datetime.now(timezone.utc)


def _refresh(db: Session, p: Payment) -> None:
    """Relit le statut chez le fournisseur ; active l'abonnement une seule fois en cas de succès."""
    if p.status != PaymentStatus.en_attente or not p.external_ref:
        return
    try:
        res = get_provider(p.provider).check_status(p.external_ref)
    except PaymentProviderError:
        return  # on réessaiera
    p.raw = res.raw or p.raw
    if res.status == "succeeded":
        plan = db.get(Plan, p.plan_id)
        sub = ent.activate(db, plan=plan, quantity=p.quantity,
                           user_id=None if p.organization_id else p.payer_user_id,
                           organization_id=p.organization_id)
        p.status = PaymentStatus.reussi
        p.subscription_id = sub.id
        _verify_payer_phone(db, p)
        p.completed_at = datetime.now(timezone.utc)
    elif res.status == "failed":
        p.status = PaymentStatus.echoue
        p.failure_reason = (res.reason or "Paiement refusé")[:200]
        p.completed_at = datetime.now(timezone.utc)


@router.get("/billing/payments/{payment_id}", response_model=PaymentOut)
def payment_status(payment_id: uuid.UUID, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    """L'application interroge ce point jusqu'au succès ou à l'échec."""
    p = db.get(Payment, payment_id)
    if p is None or p.payer_user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Paiement introuvable")
    _refresh(db, p)
    db.commit()
    return _payment_out(db, p)


@router.get("/billing/payments", response_model=list[PaymentOut])
def my_payments(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    rows = db.scalars(
        select(Payment).where(Payment.payer_user_id == user.id).order_by(Payment.created_at.desc()).limit(50)
    ).all()
    return [_payment_out(db, p) for p in rows]


@router.api_route("/billing/callback/{provider}", methods=["POST", "PUT"], status_code=204)
async def provider_callback(provider: str, request: Request, db: Session = Depends(get_db)):
    """Rappel du fournisseur. Son contenu sert seulement à retrouver le paiement :
    le statut est relu auprès du fournisseur, jamais pris tel quel."""
    try:
        data = await request.json()
    except Exception:
        return
    ref = data.get("referenceId") or data.get("financialTransactionId")
    external_id = data.get("externalId")
    p = None
    if ref:
        p = db.scalar(select(Payment).where(Payment.external_ref == ref, Payment.provider == provider))
    if p is None and external_id:
        try:
            p = db.get(Payment, uuid.UUID(str(external_id)))
        except ValueError:
            p = None
    if p is not None and p.provider == provider:
        _refresh(db, p)
        db.commit()
