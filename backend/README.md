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
| POST | `/auth/code` | public | Envoie un code SMS à 6 chiffres (`inscription` ou `mot_de_passe`) ; 1 par minute, 5 par heure (429) |
| POST | `/auth/register` | public | Inscription (toujours en conducteur) : nom, numéro, mot de passe, code SMS, conditions acceptées ; renvoie un jeton |
| POST | `/auth/password/reset` | public | Nouveau mot de passe avec le code SMS ; renvoie un jeton |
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

Le minimum demandé à l'inscription (application et site) :

- **nom et prénom** ;
- **numéro de téléphone vérifié** par un code SMS. Le code a 6 chiffres, expire après 10 minutes et accepte 5 essais. Le serveur ne garde que son empreinte. Une nouvelle demande annule le code précédent ;
- **mot de passe** de 8 caractères au moins ;
- **conditions d'utilisation acceptées** : la date et la version sont enregistrées.

Les numéros sont normalisés (`app/core/phone.py`) : `+237 677-12-34-56` devient `677123456`. Les numéros étrangers sont gardés sous la forme `+indicatif…`. La connexion accepte toutes les écritures, et les comptes créés avant la normalisation restent accessibles. « Mot de passe oublié » répond de la même façon que le numéro ait un compte ou non.

Envoi des SMS (`app/services/sms.py`) : le fournisseur `console` écrit le code dans les journaux du serveur, ce qui suffit pour le développement. **Un fournisseur réel est à brancher avant la sortie publique** (agrégateur local, Orange, MTN). `OTP_DEBUG=true` renvoie le code dans la réponse : à réserver aux tests et aux démonstrations, jamais en production.

## Monétisation

- **Droits** (`app/services/entitlements.py`) : gratuit pour tous (alertes de sécurité, signalements, un axe hors ligne) ; le premium et les offres d'organisation ajoutent des droits. Les alertes de sécurité ne sont jamais payantes. Les chauffeurs d'une flotte abonnée reçoivent le premium, pas le tableau de bord.
- **Offres** (`scripts/seed_plans.py`) : pass voyage, premium semaine et mois, flotte Essentiel et Pro par véhicule (au mois ou à l'année, 12 mois pour le prix de 10), lieu partenaire ; API données, rapports institutions et partenariat assureur sur devis. Les prix sont des hypothèses à valider.
- **Paiement** (`app/services/payments.py`) : une interface et un fournisseur par opérateur. MTN MoMo est branché (API Collection) ; Orange Money attend le compte marchand. Le mode simulation doit être coupé en production (`PAYMENTS_SIMULATION=false`).
- **Score de conduite** (`app/services/driving_score.py`) : chaque trajet part de 100 ; on retire 0,8 point par % du temps au-dessus de la limite (tolérance 10 %, 5 km/h au moins), 2 points par excès d'au moins 5 s et 3 points par freinage brusque (≤ -3,5 m/s²), ces deux derniers pour 100 km (base minimale 30 km). Limite retenue : zone, sinon dernier panneau, sinon limite du tronçon ; annotations validées seulement. Score du mois = moyenne pondérée par la distance. À ajuster avec le pilote.
- **Offre pilote** : `python -m scripts.grant_pilot --org <id> --vehicules 5 --jours 60 --offre flotte_essentiel_mois` ouvre un abonnement offert, sans paiement.
- **Consentements** : la trace d'un trajet est refusée (code 451) sans l'accord du conducteur ; le partage du score avec un assureur ou un employeur a son propre consentement.
