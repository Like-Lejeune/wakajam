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
