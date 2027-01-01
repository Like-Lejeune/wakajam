# WakaJam

**Voyager en paix.** Assistant routier pour les axes de voyage du Cameroun : limitations de vitesse, dangers et panneaux annoncés à voix haute, même quand le panneau a disparu, et même sans réseau.

*Waka* (pidgin camerounais) : marcher, voyager. *Jam* (fulfulde) : la paix.

## Ce que contient le dépôt

| Dossier | Contenu | Technologies |
| --- | --- | --- |
| [`backend/`](backend/README.md) | API : comptes et rôles, axes découpés en tronçons, annotations avec validation, vidéos de relevé, traces GPS, signalements, paquets hors ligne | FastAPI, PostgreSQL + PostGIS, Alembic |
| [`admin/`](admin/README.md) | Administration : annotation sur carte et sur vidéo, validation, axes, comptes | React, Vite, TypeScript, MapLibre |
| [`mobile/`](mobile/README.md) | Application conducteur : guidage vocal hors ligne, alertes selon la vitesse, signalements, remontée des traces | Flutter (Android) |
| [`passerelle/`](passerelle/README.md) | Passerelle de bip : téléphone Android qui reçoit les bips de vérification des numéros (gratuit) | Kotlin (Android) |
| [`site/`](site/README.md) | Site vitrine bilingue (FR / EN) : présentation, offres, téléchargement ; `site/public/` est prêt à mettre en ligne | HTML, CSS, JavaScript, Python (construction) |
| [`brand/`](brand/README.md) | Logo (piste C), icônes, couleurs, polices, règles d'usage | SVG, PNG |
| `docker-compose.yml` | PostGIS et Redis pour le développement | Docker |

## Démarrer en local

```bash
docker compose up -d                          # base PostGIS + Redis

cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env                          # changer JWT_SECRET
alembic upgrade head
python -m scripts.create_admin 6XXXXXXXX "Votre nom"
uvicorn app.main:app --reload                 # http://localhost:8000/docs

cd ../admin
cp .env.example .env
npm install && npm run dev                    # http://localhost:5173

cd ../mobile                                  # voir mobile/README.md
flutter create --project-name wakajam --org cm.wakajam --platforms android .
flutter pub get
flutter run --dart-define=API_URL=http://<IP du PC>:8000
```

## Principes

- **Le guidage ne dépend jamais du réseau ni d'un modèle d'IA** : chaque axe est téléchargé en paquet hors ligne, et les alertes sont calculées sur le téléphone.
- **Les données de référence sont validées par un humain** : les agents annotent, un superviseur valide ; les signalements des conducteurs et les détections automatiques passent par le même circuit.
- **Seuls les axes de voyage sont couverts** : l'application ne trace rien en ville.

## Tests

```bash
cd backend && TEST_DATABASE_URL=postgresql+psycopg://route:route@localhost:5432/route_test pytest
cd admin && npm run typecheck
cd mobile && flutter test
```

## État

Version de développement, avant le pilote. Prochaines étapes : traitement automatique des traces (vitesses habituelles, freinages, chocs), déploiement du pilote, essais sur le tronçon pilote.
