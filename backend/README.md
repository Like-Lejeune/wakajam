# WakaJam — API (v0.6)

API FastAPI + PostgreSQL/PostGIS : comptes et rôles, axes et tronçons, annotations avec circuit de validation.

## Démarrage

```bash
docker compose up -d                       # depuis la racine du dépôt : PostGIS + Redis
cd backend                                 # puis dans ce dossier
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env                       # puis changer JWT_SECRET
alembic upgrade head                       # crée PostGIS et toutes les tables
python -m scripts.create_admin 6XXXXXXXX "Yves"
python -m scripts.seed_plans               # offres (prix à valider)
uvicorn app.main:app --reload              # documentation : http://localhost:8000/docs
```

## Endpoints

| Méthode | Chemin | Rôles | Rôle de l'endpoint |
| --- | --- | --- | --- |
| POST | `/auth/register` | public | Inscription libre (toujours en conducteur) : nom, numéro, mot de passe, conditions acceptées ; renvoie un jeton |
| PATCH | `/me` | connecté | Changer son nom |
| POST | `/me/delete` | conducteur | Supprimer son compte (mot de passe demandé). Trajets effacés ; signalements et paiements gardés sans identité ; la flotte passe à un gestionnaire, sinon elle est fermée |
| GET | `/billing/providers` | public | Moyens de paiement ouverts sur ce serveur |
| POST | `/me/phone/verify` | connecté | Vérifier son numéro : renvoie le numéro WakaJam à biper et un secret de suivi |
| POST | `/auth/password/bip` | public | Mot de passe oublié, étape 1 : même réponse que le numéro ait un compte ou non |
| GET | `/auth/bip/{id}?secret=` | public | État de la vérification : en attente, confirmée, expirée, utilisée |
| POST | `/auth/password/reset` | public | Mot de passe oublié, étape 2 (après le bip) ; renvoie un jeton |
| POST | `/passerelle/appels` | passerelle (`X-Passerelle-Token`) | Appel reçu par la passerelle : confirme les vérifications en attente pour ce numéro |
| POST | `/auth/login` | tous | Connexion par téléphone et mot de passe, renvoie un jeton |
| GET | `/auth/me` | connecté | Compte courant |
| POST / GET | `/users` | admin / admin, superviseur | Créer et lister les comptes |
| POST | `/axes` | admin | Créer un axe à partir de son tracé, découpé automatiquement |
| GET | `/axes` | connecté | Lister les axes (utilisé par l'application) |
| GET | `/axes/{id}/package?since_version=N` | connecté | Paquet hors ligne : tracé avec PK, tronçons, annotations validées ; 304 si déjà à jour |
| GET / PUT | `/me/preferences` | connecté | Préférences du guide vocal |
| GET | `/axes/{id}`, `/axes/{id}/geojson` | équipe | Consulter un axe |
| POST | `/axes/{id}/segment` | admin | Redécouper un axe |
| GET | `/axes/{id}/segments` | équipe | Tronçons en GeoJSON, filtrables par PK |
| PATCH | `/axes/{id}/segments/{sid}` | admin, superviseur | Limitation et type de zone d'un tronçon |
| POST / GET | `/annotations` | équipe | Créer (PK et tronçon calculés) et filtrer |
| PATCH / DELETE | `/annotations/{id}` | auteur ou superviseur | Modifier ou supprimer |
| POST | `/annotations/{id}/submit` | auteur | Brouillon ou rejetée → soumise |
| POST | `/annotations/{id}/validate` | admin, superviseur | Soumise → validée (le paquet de l'axe change de version) |
| POST | `/annotations/{id}/reject` | admin, superviseur | Soumise → rejetée, commentaire obligatoire |
| GET | `/annotations/{id}/history` | équipe | Historique complet |
| POST | `/survey-videos` | équipe | Envoi d'une vidéo de relevé (multipart : `video`, `track` .gpx/.json facultatif, `axis_id`, `direction`, `started_at`) |
| POST | `/survey-videos/{id}/track` | équipe | Ajouter ou remplacer la trace GPS |
| GET | `/survey-videos?axis_id=`, `/survey-videos/{id}` | équipe | Liste ; détail avec la trace (offset, position, PK) et un lien de lecture valable 2 h |
| GET | `/survey-videos/{id}/stream?token=` | lien signé | Lecture avec avance rapide (requêtes Range) |
| POST | `/survey-videos/{id}/resync` | équipe | Recaler la trace sur l'image (`shift_ms`) |
| DELETE | `/survey-videos/{id}` | admin, superviseur | Supprimer (les annotations restent) |
| POST | `/telemetry/batch` | connecté | Lot de points d'un trajet (jusqu'à 2 000) ; rejouable sans doublon |
| POST | `/reports` | connecté | Signalement (danger, nid-de-poule, chaussée dégradée, autre) ; fusionné avec un signalement identique à moins de 150 m |
| POST | `/reports/{id}/vote` | connecté | « Toujours là ? » : un vote par conducteur ; retiré quand les « non » dépassent les « oui » de 2 |
| GET | `/axes/{id}/reports` | connecté | Signalements en cours (non expirés, non infirmés) |
| GET | `/plans` | public | Offres affichées (conducteurs, flottes, partenaires) |
| GET | `/billing/plans/{code}/quote?quantity=N` | public | Devis avec la remise de volume (flottes : -10 % dès 10 véhicules, -20 % dès 50) |
| POST | `/billing/checkout` | connecté | Achat par mobile money (`simulation`, `mtn_momo`, `orange_money` à venir) |
| GET | `/billing/payments/{id}`, `/billing/payments` | payeur | Statut relu chez le fournisseur ; active l'abonnement en cas de succès |
| POST/PUT | `/billing/callback/{fournisseur}` | fournisseur | Rappel ; ne sert qu'à retrouver le paiement, le statut est toujours relu |
| GET | `/me/entitlements` | connecté | Droits du compte et leur origine (offre perso ou organisation) |
| GET / PUT | `/me/consents` | connecté | Consentements : partage des trajets, partage du score |
| POST | `/organizations`, GET `/organizations/mine` | connecté | Créer son organisation (flotte, assureur, partenaire, institution, intégrateur) |
| GET / POST / DELETE | `/organizations/{id}/members` | gestionnaire | Membres et rôles (propriétaire, gestionnaire, chauffeur) |
| GET / POST | `/organizations/{id}/vehicles` | gestionnaire | Véhicules, dans la limite payée ; le chauffeur rattaché devient membre |
| PATCH / DELETE | `/organizations/{id}/vehicles/{vid}` | gestionnaire | Nom, chauffeur (`""` pour le retirer), mise à l'arrêt ; remise en service dans la limite payée (402 sinon) |
| GET | `/organizations/{id}/overview` | gestionnaire | Abonnement en cours, véhicules actifs et payés, chauffeurs |
| GET | `/organizations/{id}/report?month=AAAA-MM` | gestionnaire | Rapport mensuel : score par chauffeur (si consentement), excès, freinages, tronçons à risque ; 402 sans offre flotte |

« Équipe » = admin, superviseur, agent. Un point à plus de 150 m de l'axe est refusé.
Une annotation validée qui est modifiée repasse en revue.

## Tests

Ils tournent contre une vraie base PostGIS, vidée à chaque lancement :

```bash
createdb route_test   # ou via docker exec
TEST_DATABASE_URL=postgresql+psycopg://route:route@localhost:5432/route_test pytest
```

## Notes

- Distances calculées en UTM 32N (`METRIC_SRID=32632`), adapté à Yaoundé–Douala ; 32633 pour les axes à l'est de 12°E.
- Nouvelle migration après un changement de modèle : `alembic revision --autogenerate -m "description"`.
- `python -m scripts.segment_axis YDE-DLA` redécoupe un axe en ligne de commande.
- Les vidéos sont stockées dans `MEDIA_DIR` (disque du serveur). Prévoir de la place : environ 1 Go par heure de vidéo en 1080p.
- Derrière un proxy (Nginx), autoriser les gros envois : `client_max_body_size 4G;`.

L'application mobile est dans `../mobile/`, l'administration dans `../admin/`.

Durée de vie d'un signalement sans nouvelle confirmation : 3 h pour un danger, 24 h pour « autre », 30 jours pour un nid-de-poule ou une chaussée dégradée.

Prochaine étape : traitement des traces (vitesses habituelles par tronçon, points de freinage, chocs répétés → annotations « à vérifier »), signalements dans l'administration.

## Identification des comptes

**Inscription libre.** On demande le nom et prénom, le numéro, un mot de passe de 8 caractères au moins, et l'acceptation des conditions (date et version enregistrées). Le guide gratuit ne demande rien de plus.

**Vérification du numéro, seulement quand elle sert.** Il y a deux façons de vérifier un numéro, toutes deux gratuites :

- **Bip** : l'utilisateur appelle le numéro WakaJam depuis sa puce. La passerelle (`passerelle/`, un téléphone Android) rejette l'appel, donc l'appelant ne paie rien, et transmet le numéro appelant au serveur.
- **Paiement mobile money** : un paiement réussi depuis le numéro du compte vérifie ce numéro.

Elle est exigée dans deux cas :

- **Rejoindre une flotte** : un gérant ne peut ajouter qu'un compte vérifié (sinon 409, avec la marche à suivre).
- **Mot de passe oublié** : un bip depuis le numéro du compte.

Une vérification expire après 10 minutes. Un numéro peut en lancer 10 par heure au maximum. Le secret remis au demandeur empêche un tiers de suivre ou d'utiliser sa vérification. Limite connue : un numéro appelant peut en théorie être usurpé, donc le bip vaut moins qu'un SMS. Il est réservé à ces deux usages.

**Réglages :**

- `BIP_NUMBER` : numéro affiché, celui de la puce de la passerelle.
- `BIP_GATEWAY_TOKEN` : secret partagé avec la passerelle.
- `BIP_SIMULATION=true` : permet de confirmer un bip sans appel, pour les tests et les démonstrations. Jamais en production.

**Numéros normalisés** (`app/core/phone.py`) : `+237 677-12-34-56` devient `677123456`, et les numéros étrangers sont gardés en `+indicatif…`. La connexion accepte toutes les écritures.

## Monétisation

- **Droits** (`app/services/entitlements.py`) : gratuit pour tous (alertes de sécurité, signalements, un axe hors ligne) ; le premium et les offres d'organisation ajoutent des droits. Les alertes de sécurité ne sont jamais payantes. Les chauffeurs d'une flotte abonnée reçoivent le premium, pas le tableau de bord.
- **Offres** (`scripts/seed_plans.py`) : pass voyage, premium semaine et mois, flotte Essentiel et Pro par véhicule (au mois ou à l'année, 12 mois pour le prix de 10), lieu partenaire ; API données, rapports institutions et partenariat assureur sur devis. Les prix sont des hypothèses à valider.
- **Paiement** (`app/services/payments.py`) : une interface et un fournisseur par opérateur. MTN MoMo est branché (API Collection) ; Orange Money attend le compte marchand. Le mode simulation est coupé par défaut ; `PAYMENTS_SIMULATION=true` seulement en développement.
- **Score de conduite** (`app/services/driving_score.py`) : chaque trajet part de 100 ; on retire 0,8 point par % du temps au-dessus de la limite (tolérance 10 %, 5 km/h au moins), 2 points par excès d'au moins 5 s et 3 points par freinage brusque (≤ -3,5 m/s²), ces deux derniers pour 100 km (base minimale 30 km). Limite retenue : zone, sinon dernier panneau, sinon limite du tronçon ; annotations validées seulement. Score du mois = moyenne pondérée par la distance. À ajuster avec le pilote.
- **Offre pilote** : `python -m scripts.grant_pilot --org <id> --vehicules 5 --jours 60 --offre flotte_essentiel_mois` ouvre un abonnement offert, sans paiement.
- **Consentements** : la trace d'un trajet est refusée (code 451) sans l'accord du conducteur ; le partage du score avec un assureur ou un employeur a son propre consentement.
