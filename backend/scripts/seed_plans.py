"""Crée ou met à jour les offres WakaJam.

Usage : python -m scripts.seed_plans

LES PRIX SONT DES HYPOTHÈSES DE DÉPART, À VALIDER auprès des premières agences et des conducteurs
du pilote. On les change ici puis on relance le script : les abonnements en cours ne bougent pas.
"""

from sqlalchemy import select

from app.db.base import SessionLocal
from app.models import Plan
from app.models.enums import Feature as F
from app.models.enums import PlanAudience

PREMIUM = [F.hors_ligne_tous_axes, F.alertes_selon_vitesse, F.musique, F.detection_fatigue,
           F.historique_trajets, F.score_conduite]

PLANS = [
    # Conducteurs (paiement MTN MoMo / Orange Money)
    dict(code="pass_voyage", name="Pass voyage (24 h)", audience=PlanAudience.particulier,
         price_xaf=200, period_days=1, features=PREMIUM),
    dict(code="premium_semaine", name="Premium semaine", audience=PlanAudience.particulier,
         price_xaf=1000, period_days=7, features=PREMIUM),
    dict(code="premium_mois", name="Premium mois", audience=PlanAudience.particulier,
         price_xaf=3000, period_days=30, features=PREMIUM),
    # Flottes : prix par véhicule et par mois ; les chauffeurs ont le premium inclus.
    # Remises de volume (-10 % dès 10 véhicules, -20 % dès 50) : app/services/pricing.py.
    dict(code="flotte_essentiel_mois", name="Flotte Essentiel (par véhicule, mois)", audience=PlanAudience.organisation,
         org_type="flotte", price_xaf=3500, per_unit=True, unit_label="véhicule", period_days=30,
         features=PREMIUM + [F.tableau_de_bord_flotte]),
    dict(code="flotte_pro_mois", name="Flotte Pro (par véhicule, mois)", audience=PlanAudience.organisation,
         org_type="flotte", price_xaf=6000, per_unit=True, unit_label="véhicule", period_days=30,
         features=PREMIUM + [F.tableau_de_bord_flotte, F.suivi_en_direct]),
    # À l'année : 12 mois pour le prix de 10
    dict(code="flotte_essentiel_an", name="Flotte Essentiel (par véhicule, an)", audience=PlanAudience.organisation,
         org_type="flotte", price_xaf=35000, per_unit=True, unit_label="véhicule", period_days=365,
         features=PREMIUM + [F.tableau_de_bord_flotte]),
    dict(code="flotte_pro_an", name="Flotte Pro (par véhicule, an)", audience=PlanAudience.organisation,
         org_type="flotte", price_xaf=60000, per_unit=True, unit_label="véhicule", period_days=365,
         features=PREMIUM + [F.tableau_de_bord_flotte, F.suivi_en_direct]),
    # Ancienne offre unique (5 000 FCFA) : retirée de la vente, les abonnements en cours continuent
    dict(code="flotte_mois", name="Flotte (ancienne offre)", audience=PlanAudience.organisation,
         org_type="flotte", price_xaf=5000, per_unit=True, unit_label="véhicule", period_days=30,
         features=PREMIUM + [F.tableau_de_bord_flotte], is_public=False, is_active=False),
    # Partenaires sur la route (stations, restaurants, hôtels, garages) : par lieu et par mois
    dict(code="partenaire_mois", name="Lieu partenaire (mois)", audience=PlanAudience.organisation,
         org_type="partenaire", price_xaf=15000, per_unit=True, unit_label="lieu", period_days=30,
         features=[F.lieux_partenaires]),
    # Offres sur devis (non affichées dans l'application) : prix fixés au contrat
    dict(code="api_donnees_mois", name="API données routières (mois)", audience=PlanAudience.organisation,
         org_type="integrateur", price_xaf=0, period_days=30, features=[F.acces_api], is_public=False),
    dict(code="rapports_institution_an", name="Rapports état des routes (an)", audience=PlanAudience.organisation,
         org_type="institution", price_xaf=0, period_days=365, features=[F.rapports_donnees], is_public=False),
    dict(code="assureur_an", name="Partenariat assureur (an)", audience=PlanAudience.organisation,
         org_type="assureur", price_xaf=0, period_days=365, features=[F.rapports_donnees], is_public=False),
]

if __name__ == "__main__":
    with SessionLocal() as db:
        for spec in PLANS:
            spec = {**spec, "features": [f.value for f in spec["features"]]}
            plan = db.scalar(select(Plan).where(Plan.code == spec["code"]))
            if plan is None:
                db.add(Plan(**spec))
                print(f"+ {spec['code']}")
            else:
                for k, v in spec.items():
                    setattr(plan, k, v)
                print(f"~ {spec['code']}")
        db.commit()
