# WakaJam — administration (v0.2, React + Vite + TypeScript)

Annotation des axes sur carte, file de validation, gestion des axes et des comptes.

## Lancer

```bash
cd admin
cp .env.example .env        # VITE_API_URL=http://localhost:8000
npm install
npm run dev                 # http://localhost:5173
```

L'API doit autoriser l'origine `http://localhost:5173` (`CORS_ORIGINS` dans `backend/.env`, déjà la valeur par défaut).
Se connecter avec le compte créé par `python -m scripts.create_admin`.

## Ce que l'on peut faire

| Écran | Rôles | Contenu |
| --- | --- | --- |
| Axes | tous | Liste des axes ; l'admin importe un tracé GeoJSON (morceaux raccordés automatiquement, sens inversable) et redécoupe |
| Carte d'un axe | tous | Clic sur la carte = nouvelle annotation ; formulaire par catégorie ; fin de zone par un second clic ; filtres par statut |
| Détail d'une annotation | tous | Modifier, soumettre, supprimer selon les droits ; valider ou rejeter (superviseur, admin) ; historique |
| Vidéos de relevé | tous | Envoi d'une vidéo et de sa trace GPS depuis la carte de l'axe ; lecture avec la carte qui suit ; « Annoter ici » ; calage de la trace |
| Validation | admin, superviseur | Annotations soumises ou à vérifier, par axe |
| Comptes | admin | Liste et création des comptes |

### Espace flotte (agences, transporteurs)

Un gérant crée son compte depuis l'écran de connexion (« Créer un compte »), puis sa flotte. Les comptes conducteurs arrivent directement dans cet espace ; l'équipe y accède par le lien « Flottes ».

| Écran | Contenu |
| --- | --- |
| Ma flotte | Création de la flotte, abonnement en cours, véhicules actifs et payés, chauffeurs |
| Véhicules | Ajout (immatriculation, nom, chauffeur par téléphone), changement de chauffeur, mise à l'arrêt, retrait |
| Chauffeurs | Ajout de chauffeurs et de gestionnaires par leur numéro WakaJam, retrait |
| Rapport | Mois au choix : score de la flotte, tableau par chauffeur (masqué sans son accord), tronçons où la flotte dépasse le plus ; impression |
| Abonnement | Essentiel ou Pro, au mois ou à l'année, nombre de véhicules et remise, paiement MTN MoMo / Orange Money, suivi du paiement |

En développement (`npm run dev`), le paiement « Simulation » est proposé : un numéro finissant par 0 échoue, les autres réussissent. En production, il n'apparaît que si `VITE_PAYMENTS_SIMULATION=true`.

Couleurs sur la carte : gris brouillon, orange soumise, vert validée, rouge rejetée, violet à vérifier.

## Faire un relevé vidéo

1. Fixer le téléphone au pare-brise et lancer en même temps la caméra et une application d'enregistrement GPS qui exporte en GPX (par exemple « GPS Logger » sur Android, réglée sur 1 point par seconde).
2. Rouler sur l'axe, puis arrêter les deux enregistrements.
3. Dans l'administration, ouvrir l'axe, « Envoyer une vidéo » : choisir la vidéo et le fichier GPX. L'heure de la première image est proposée d'après le fichier : la vérifier.
4. Ouvrir la vidéo : le point orange suit la lecture sur la carte. Mettre en pause sur un élément et appuyer sur « Annoter ici » (touche A).
5. Si le point orange est en avance ou en retard sur l'image, utiliser « Caler la trace sur l'image » sur un repère net (pont, carrefour).

## Récupérer le tracé du tronçon pilote

1. Ouvrir [overpass turbo](https://overpass-turbo.eu), zoomer sur le tronçon.
2. Sélectionner les routes du parcours (ou dessiner la ligne sur [geojson.io](https://geojson.io)).
3. Exporter en GeoJSON, puis l'importer dans « Nouvel axe ».

## Notes

- Fond de carte : tuiles publiques OpenStreetMap, à réserver au développement. En production, utiliser un fournisseur de tuiles ou son propre serveur.
- Le jeton est gardé dans le `sessionStorage` de l'onglet : il disparaît à la fermeture du navigateur.
- Vérifié : compilation TypeScript, build Vite, et deux parcours complets dans un navigateur headless contre l'API : annotation sur carte (import d'un tracé, soumission, validation, historique, refus d'un point hors de la route) et annotation sur vidéo (envoi vidéo + GPX, lecture, annotation à 15 s, calage).
