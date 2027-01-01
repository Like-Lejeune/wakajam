import enum


class Role(str, enum.Enum):
    admin = "admin"
    superviseur = "superviseur"
    agent = "agent"
    conducteur = "conducteur"


class AnnotationCategory(str, enum.Enum):
    limitation_vitesse = "limitation_vitesse"
    virage = "virage"
    pont = "pont"
    village = "village"
    ecole = "ecole"
    marche = "marche"
    nid_de_poule = "nid_de_poule"
    chaussee_degradee = "chaussee_degradee"
    danger = "danger"
    station_service = "station_service"
    aire_repos = "aire_repos"
    hopital = "hopital"
    gendarmerie = "gendarmerie"
    autre = "autre"


class AnnotationStatus(str, enum.Enum):
    brouillon = "brouillon"
    soumise = "soumise"
    validee = "validee"
    rejetee = "rejetee"
    a_verifier = "a_verifier"  # écart détecté par les données des téléphones


class AnnotationSource(str, enum.Enum):
    agent = "agent"            # priorité 1
    automatique = "automatique"  # priorité 2
    communaute = "communaute"    # priorité 3


class DetailLevel(str, enum.Enum):
    minimal = "minimal"
    standard = "standard"
    complet = "complet"


class ReportStatus(str, enum.Enum):
    actif = "actif"
    confirme = "confirme"
    expire = "expire"
    infirme = "infirme"


# --- Monétisation ------------------------------------------------------------


class OrgType(str, enum.Enum):
    flotte = "flotte"            # agence de voyage, transporteur, livraison
    assureur = "assureur"
    partenaire = "partenaire"    # station-service, restaurant, hôtel, garage
    institution = "institution"  # ministère, commune, ONG, bailleur
    integrateur = "integrateur"  # client de l'API de données


class MemberRole(str, enum.Enum):
    proprietaire = "proprietaire"
    gestionnaire = "gestionnaire"
    chauffeur = "chauffeur"


class PlanAudience(str, enum.Enum):
    particulier = "particulier"
    organisation = "organisation"


class SubscriptionStatus(str, enum.Enum):
    active = "active"
    expiree = "expiree"
    annulee = "annulee"


class PaymentStatus(str, enum.Enum):
    en_attente = "en_attente"
    reussi = "reussi"
    echoue = "echoue"


class Feature(str, enum.Enum):
    """Droits d'accès. Les alertes de sécurité ne sont JAMAIS un droit payant."""

    # Gratuit pour tous
    alertes_securite = "alertes_securite"
    signalements = "signalements"
    hors_ligne_un_axe = "hors_ligne_un_axe"
    # Premium conducteur
    hors_ligne_tous_axes = "hors_ligne_tous_axes"
    alertes_selon_vitesse = "alertes_selon_vitesse"
    musique = "musique"
    detection_fatigue = "detection_fatigue"
    historique_trajets = "historique_trajets"
    score_conduite = "score_conduite"
    # Organisations
    tableau_de_bord_flotte = "tableau_de_bord_flotte"
    suivi_en_direct = "suivi_en_direct"  # Flotte Pro : positions en direct, alertes au gestionnaire (à venir)
    lieux_partenaires = "lieux_partenaires"
    acces_api = "acces_api"
    rapports_donnees = "rapports_donnees"
