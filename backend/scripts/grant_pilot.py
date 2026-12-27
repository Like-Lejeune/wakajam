"""Offre pilote : donne gratuitement un abonnement flotte à une organisation.

Usage :
    python -m scripts.grant_pilot --org <identifiant> --vehicules 8 [--jours 60] [--offre flotte_essentiel_mois]

Catalogue 2027 : Flotte Essentiel offerte 2 mois (60 jours) aux trois premières agences, en échange
de leurs retours. Aucun paiement n'est créé ; l'abonnement apparaît dans l'espace flotte comme les autres.
"""

import argparse
import uuid
from datetime import timedelta

from sqlalchemy import select

from app.db.base import SessionLocal
from app.models import Organization, Plan, Subscription
from app.models.enums import SubscriptionStatus
from app.services.entitlements import _now


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--org", required=True, help="identifiant de l'organisation")
    ap.add_argument("--vehicules", type=int, required=True)
    ap.add_argument("--jours", type=int, default=60)
    ap.add_argument("--offre", default="flotte_essentiel_mois")
    a = ap.parse_args()

    with SessionLocal() as db:
        org = db.get(Organization, uuid.UUID(a.org))
        if org is None:
            raise SystemExit("Organisation introuvable")
        plan = db.scalar(select(Plan).where(Plan.code == a.offre))
        if plan is None or plan.org_type != "flotte":
            raise SystemExit("Offre flotte introuvable")
        now = _now()
        sub = Subscription(plan_id=plan.id, organization_id=org.id, quantity=a.vehicules,
                           status=SubscriptionStatus.active, starts_at=now, ends_at=now + timedelta(days=a.jours))
        db.add(sub)
        db.commit()
        print(f"{org.name} : {plan.name}, {a.vehicules} véhicule(s), jusqu'au {sub.ends_at:%d/%m/%Y}")


if __name__ == "__main__":
    main()
