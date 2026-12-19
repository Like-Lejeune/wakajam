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
| POST | `/billing/checkout` | connecté | Achat par mobile money (`simulation`, `mtn_momo`, `orange_money` à venir) |
| GET | `/billing/payments/{id}`, `/billing/payments` | payeur | Statut relu chez le fournisseur ; active l'abonnement en cas de succès |
| POST/PUT | `/billing/callback/{fournisseur}` | fournisseur | Rappel ; ne sert qu'à retrouver le paiement, le statut est toujours relu |
| GET | `/me/entitlements` | connecté | Droits du compte et leur origine (offre perso ou organisation) |
| GET / PUT | `/me/consents` | connecté | Consentements : partage des trajets, partage du score |
| POST | `/organizations`, GET `/organizations/mine` | connecté | Créer son organisation (flotte, assureur, partenaire, institution, intégrateur) |
| GET / POST / DELETE | `/organizations/{id}/members` | gestionnaire | Membres et rôles (propriétaire, gestionnaire, chauffeur) |
| GET / POST | `/organizations/{id}/vehicles` | gestionnaire | Véhicules, dans la limite payée ; le chauffeur rattaché devient membre |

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

## Monétisation

- **Droits** (`app/services/entitlements.py`) : gratuit pour tous (alertes de sécurité, signalements, un axe hors ligne) ; le premium et les offres d'organisation ajoutent des droits. Les alertes de sécurité ne sont jamais payantes. Les chauffeurs d'une flotte abonnée reçoivent le premium, pas le tableau de bord.
- **Offres** (`scripts/seed_plans.py`) : pass voyage, premium semaine et mois, flotte par véhicule, lieu partenaire ; API données, rapports institutions et partenariat assureur sur devis. Les prix sont des hypothèses à valider.
- **Paiement** (`app/services/payments.py`) : une interface et un fournisseur par opérateur. MTN MoMo est branché (API Collection) ; Orange Money attend le compte marchand. Le mode simulation doit être coupé en production (`PAYMENTS_SIMULATION=false`).
- **Consentements** : la trace d'un trajet est refusée (code 451) sans l'accord du conducteur ; le partage du score avec un assureur ou un employeur a son propre consentement.
