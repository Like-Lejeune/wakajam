"""Prix d'un achat : prix de l'offre × quantité, avec les remises de volume des flottes.

Remises (catalogue 2027, à valider pendant le pilote) : -10 % dès 10 véhicules, -20 % dès 50.
Le paiement à l'année est une offre à part (12 mois pour le prix de 10), pas une remise ici.
"""

from app.models import Plan

VOLUME_DISCOUNTS = [(50, 20), (10, 10)]  # (à partir de N unités, remise en %)


def discount_percent(plan: Plan, quantity: int) -> int:
    if not (plan.per_unit and plan.org_type == "flotte"):
        return 0
    for threshold, pct in VOLUME_DISCOUNTS:
        if quantity >= threshold:
            return pct
    return 0


def amount_xaf(plan: Plan, quantity: int) -> int:
    """Montant à payer, arrondi au franc inférieur."""
    gross = plan.price_xaf * quantity
    return gross * (100 - discount_percent(plan, quantity)) // 100
