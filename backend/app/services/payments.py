"""Paiement mobile money : une interface, plusieurs fournisseurs.

- simulation : pour le développement et les tests (aucun argent réel).
- mtn_momo   : API Collection de MTN Mobile Money (requesttopay).
- orange_money : à brancher quand le compte marchand Orange Money sera ouvert.

Règle : on ne croit jamais un rappel (callback) sur parole. Le statut final est
toujours relu auprès du fournisseur avant d'activer un abonnement.
"""

import uuid
from dataclasses import dataclass

import httpx

from app.core.config import settings


class PaymentProviderError(Exception):
    """Le fournisseur est indisponible ou a refusé la demande."""


class ProviderNotAvailable(PaymentProviderError):
    """Fournisseur non configuré ou désactivé sur ce serveur."""


@dataclass
class ProviderResult:
    status: str  # "pending" | "succeeded" | "failed"
    external_ref: str | None = None
    reason: str | None = None
    raw: dict | None = None


class PaymentProvider:
    name = "base"
    instructions = ""

    def request_payment(self, *, amount_xaf: int, phone: str, payment_id: str, label: str) -> ProviderResult:
        raise NotImplementedError

    def check_status(self, external_ref: str) -> ProviderResult:
        raise NotImplementedError


class SimulationProvider(PaymentProvider):
    """Paiement fictif. Un numéro qui finit par 0 échoue, les autres réussissent à la vérification."""

    name = "simulation"
    instructions = "Paiement simulé (aucun argent réel)."

    def request_payment(self, *, amount_xaf, phone, payment_id, label):
        outcome = "ko" if phone.strip().endswith("0") else "ok"
        return ProviderResult(status="pending", external_ref=f"sim-{outcome}-{payment_id}", raw={"phone": phone})

    def check_status(self, external_ref):
        if external_ref.startswith("sim-ko-"):
            return ProviderResult(status="failed", external_ref=external_ref, reason="Solde insuffisant (simulé)")
        return ProviderResult(status="succeeded", external_ref=external_ref, raw={"simulated": True})


class MtnMomoProvider(PaymentProvider):
    """MTN MoMo — API Collection (demande de paiement envoyée sur le téléphone du payeur)."""

    name = "mtn_momo"
    instructions = "Validez le paiement sur votre téléphone (menu MoMo *126#)."

    def __init__(self, client: httpx.Client | None = None):
        if not (settings.momo_subscription_key and settings.momo_api_user and settings.momo_api_key):
            raise ProviderNotAvailable("MTN MoMo n'est pas configuré sur ce serveur")
        self._client = client or httpx.Client(base_url=settings.momo_base_url, timeout=20)

    def _token(self) -> str:
        r = self._client.post(
            "/collection/token/",
            auth=(settings.momo_api_user, settings.momo_api_key),
            headers={"Ocp-Apim-Subscription-Key": settings.momo_subscription_key},
        )
        if r.status_code != 200:
            raise PaymentProviderError(f"MTN MoMo : jeton refusé ({r.status_code})")
        return r.json()["access_token"]

    def _headers(self, token: str) -> dict:
        return {
            "Authorization": f"Bearer {token}",
            "X-Target-Environment": settings.momo_target_environment,
            "Ocp-Apim-Subscription-Key": settings.momo_subscription_key,
        }

    @staticmethod
    def _msisdn(phone: str) -> str:
        digits = "".join(c for c in phone if c.isdigit())
        return digits if digits.startswith("237") else f"237{digits}"

    def request_payment(self, *, amount_xaf, phone, payment_id, label):
        ref = str(uuid.uuid4())
        headers = self._headers(self._token()) | {
            "X-Reference-Id": ref,
            "X-Callback-Url": f"{settings.public_api_url}/billing/callback/mtn_momo",
        }
        body = {
            "amount": str(amount_xaf),
            "currency": settings.momo_currency,
            "externalId": payment_id,
            "payer": {"partyIdType": "MSISDN", "partyId": self._msisdn(phone)},
            "payerMessage": label[:160],
            "payeeNote": f"WakaJam {payment_id}"[:160],
        }
        r = self._client.post("/collection/v1_0/requesttopay", headers=headers, json=body)
        if r.status_code != 202:
            raise PaymentProviderError(f"MTN MoMo : demande refusée ({r.status_code})")
        return ProviderResult(status="pending", external_ref=ref, raw={"request": body})

    def check_status(self, external_ref):
        r = self._client.get(f"/collection/v1_0/requesttopay/{external_ref}", headers=self._headers(self._token()))
        if r.status_code == 404:
            return ProviderResult(status="failed", external_ref=external_ref, reason="Paiement introuvable")
        if r.status_code != 200:
            raise PaymentProviderError(f"MTN MoMo : statut indisponible ({r.status_code})")
        data = r.json()
        status = {"SUCCESSFUL": "succeeded", "FAILED": "failed", "REJECTED": "failed"}.get(
            data.get("status", ""), "pending"
        )
        return ProviderResult(status=status, external_ref=external_ref, reason=data.get("reason"), raw=data)


class OrangeMoneyProvider(PaymentProvider):
    name = "orange_money"
    instructions = "Validez le paiement sur votre téléphone (#150#)."

    def __init__(self):
        raise ProviderNotAvailable("Orange Money sera disponible à l'ouverture du compte marchand")


# Fournisseur utilisé par l'API ; remplaçable dans les tests
_overrides: dict[str, PaymentProvider] = {}


def get_provider(name: str) -> PaymentProvider:
    if name in _overrides:
        return _overrides[name]
    if name == "simulation":
        if not settings.payments_simulation:
            raise ProviderNotAvailable("Paiement simulé désactivé sur ce serveur")
        return SimulationProvider()
    if name == "mtn_momo":
        return MtnMomoProvider()
    if name == "orange_money":
        return OrangeMoneyProvider()
    raise ProviderNotAvailable(f"Fournisseur inconnu : {name}")


def available_providers() -> list[str]:
    """Fournisseurs réellement utilisables sur ce serveur (clés présentes, simulation autorisée)."""
    out = []
    for name in ("mtn_momo", "orange_money", "simulation"):
        try:
            get_provider(name)
        except ProviderNotAvailable:
            continue
        out.append(name)
    return out


def override_provider(name: str, provider: PaymentProvider | None) -> None:
    if provider is None:
        _overrides.pop(name, None)
    else:
        _overrides[name] = provider
