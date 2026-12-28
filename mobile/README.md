# WakaJam — application mobile (V1, Flutter, Android)

Guidage vocal hors ligne sur un axe : position sur l'axe (point kilométrique), sens de circulation,
annonces adaptées à la vitesse, contrôle de la limite, préférences de lecture.

## Créer le projet

Le dossier contient seulement `lib/`, `test/` et `pubspec.yaml`. Générer d'abord la partie Android :

```bash
cd mobile
flutter create --project-name wakajam --org cm.wakajam --platforms android .
flutter pub get
dart run flutter_launcher_icons   # icône WakaJam (adaptative sur Android)
flutter test                      # tests de la localisation et du moteur d'alertes
```

`flutter create .` ne remplace pas les fichiers existants de `lib/` ni `pubspec.yaml`.
Supprimer le `test/widget_test.dart` qu'il génère (il cible l'application d'exemple).

## Écran de conduite : vue route

Par défaut, l'écran de conduite montre la route vue de dessus, de nuit (`lib/ui/road_view.dart`) :
la chaussée défile sous la voiture à la vitesse mesurée, les virages suivent le tracé de l'axe, et les
dangers, panneaux, ponts et lieux utiles du paquet hors ligne (plus les signalements en cours) sont placés
selon leur distance devant le conducteur (`lib/domain/road_scene.dart`). Entre deux positions GPS, le dessin
avance au plus deux secondes à la vitesse mesurée, puis s'arrête. Si le téléphone demande moins
d'animations, la vue ne défile pas.

L'icône en haut à droite bascule vers la « vue simple » (gros chiffres et boutons) ; le choix est gardé.
Limites connues : les annotations n'indiquent ni le nombre de voies ni la voie concernée ; la voiture est
dessinée sur la voie de droite et les dangers sur la chaussée y sont placés aussi.

## Vérification automatique

À chaque envoi sur GitHub qui touche `mobile/`, l'action « Application mobile » lance `flutter analyze`
et `flutter test`, puis enregistre un aperçu en image de la vue route (`test/apercu/`).

## Charte

Thème dans `lib/ui/theme.dart` (Forêt, Latérite, Balise, Asphalte, Brume). Polices Sora et Inter embarquées dans
`assets/fonts/` (licence SIL OFL, fichiers de licence à côté) : l'application n'a besoin d'aucune connexion pour les afficher.
Logo et icône dans `assets/brand/`, produits par `brand/scripts/make_logos.py`.

## Permissions Android

Après `flutter create`, lancer `python3 tool/prepare_android.py` : nom de l'application, permissions (position, service de premier plan, réseau) et ouverture du composeur et de la messagerie. Ajouter `--http` pour un serveur sans HTTPS, pendant les essais seulement.

## APK d'essai

L'action GitHub « APK conducteur (essais) » compile un APK à chaque changement (fichier `wakajam-apk`). Pour qu'il parle au vrai serveur, créer la variable de dépôt `API_URL` (Settings → Secrets and variables → Actions → Variables). Sans elle, l'APK vise l'émulateur. Chaque APK d'essai a une signature différente : désinstaller l'ancien avant d'installer le nouveau. La version publiée aura sa propre clé.

Pendant le développement, avec une API en `http://` (sans HTTPS), ajouter sur `<application>` :
`android:usesCleartextTraffic="true"`. À retirer pour la version publiée.

Dans `android/app/build.gradle`, mettre `minSdkVersion 23` au minimum (requis par le stockage chiffré).

## Lancer sur un téléphone

```bash
flutter run --dart-define=API_URL=http://192.168.1.20:8000   # IP du PC qui fait tourner l'API
```

Sur le téléphone : vérifier qu'une voix française est installée (Réglages → Synthèse vocale), et
désactiver l'optimisation de batterie pour l'application sur les Tecno, Infinix et Itel, sinon le
système peut couper le guidage écran éteint. L'écran de premier lancement guide ces réglages.

## Organisation

| Fichier | Rôle |
| --- | --- |
| `lib/domain/axis_locator.dart` | Projection GPS → PK, détection « sur l'axe » (60 à 120 m), sens de circulation |
| `lib/domain/alert_engine.dart` | Quoi annoncer et quand : 300 m à 50 km/h, 800 m à 100 km/h ; limite en vigueur ; excès de vitesse |
| `lib/domain/phrases.dart` | Phrases lues par le guide |
| `lib/domain/voice_prefs.dart` | Préférences : niveau de détail et catégories (dangers toujours lus) |
| `lib/services/trip_controller.dart` | GPS en service de premier plan + localisation + alertes + voix |
| `lib/services/voice_service.dart` | File de lecture vocale, priorité aux alertes de sécurité, silence 10 min |
| `lib/data/` | API, jeton chiffré, paquets hors ligne et préférences dans SQLite |
| `lib/domain/trip_stats.dart` | Résumé du trajet, calculé sur le téléphone |
| `lib/ui/` | Écrans (voir ci-dessous) |

## Remontée des données (v0.2)

- **Trace du trajet** : un point par seconde, enregistré seulement sur l'axe (rien en ville), avec la vitesse, la précision, le pic d'accélération (chocs) et la décélération (freinages). Les points vont d'abord dans SQLite, puis partent par lots de 500 toutes les minutes ; sans réseau, ils attendent. Le serveur ignore les doublons si un lot est renvoyé.
- **Signaler** : bouton sur l'écran de conduite (nid-de-poule, chaussée dégradée, accident, véhicule en panne, obstacle, autre danger). Le signalement est mis en file et envoyé dès que possible.
- **Signalements des autres conducteurs** : téléchargés au démarrage puis toutes les 5 minutes, annoncés comme les annotations (« Attention, camion en panne dans 500 mètres. Signalé par plusieurs conducteurs. »). Après le passage, l'écran demande s'ils sont toujours là.

| Fichier | Rôle |
| --- | --- |
| `lib/services/telemetry_recorder.dart` | Enregistrement, accéléromètre, file d'envoi des points et signalements |
| `lib/data/local_store.dart` | Tables `trips`, `pending_points`, `pending_reports` (migration automatique de la base locale) |

## Limites de cette version

- Les commandes vocales (« répète », « prochain danger ») sont des boutons ; la reconnaissance vocale viendra ensuite.
- Un vote « toujours là ? » fait sans réseau est abandonné (pas de file pour les votes).
- Le GPS en arrière-plan passe par le service de premier plan de `geolocator`. Si un modèle de téléphone coupe quand même le guidage, on passera au module natif Kotlin prévu.

## Écrans

| Écran | Fichier | Rôle |
| --- | --- | --- |
| Premier lancement | `onboarding_screen.dart` | Présentation, position, batterie, essai de la voix |
| Accueil | `home_screen.dart` | Axes, téléchargement, mise à jour |
| Préparer le trajet | `prepare_screen.dart` | Sens, GPS, dangers et signalements, « Démarrer » |
| Conduite | `drive_screen.dart` | Vue route ou vue simple |
| Fin de trajet | `summary_screen.dart` | Distance, durée, vitesses, excès, signalements |
| Mon compte | `account_screen.dart` | Nom, numéro, flotte, partage des trajets et du score, réglages, déconnexion |
| Supprimer mon compte | `delete_account_screen.dart` | Suppression définitive, confirmée par le mot de passe |
| Mon offre | `offers_screen.dart` | Offre en cours ; achat MoMo / Orange Money si autorisé |

- **Sens** : le sens choisi avant le départ sert jusqu'à ce que le GPS mesure le vrai sens, qui l'emporte toujours.
- **Score** : il se calcule à partir des trajets. Partager son score active donc le partage des trajets, et couper les trajets coupe le score.
- **Déconnexion** : l'accord de partage, les réglages et les envois en attente sont effacés, pour que la personne suivante parte de zéro. Les axes téléchargés restent.

## Achat dans l'application

Coupé par défaut (`PAIEMENT_APP=false`). Google Play impose sa facturation pour vendre un service numérique dans une application, et le Cameroun ne fait pas partie des pays où un autre paiement est accepté. La version du Play Store ne montre donc ni prix ni lien d'achat. Pour un APK distribué autrement : `--dart-define=PAIEMENT_APP=true`. Il faut aussi qu'un moyen de paiement soit ouvert sur le serveur (`GET /billing/providers`).

La limite d'un seul axe hors ligne en gratuit ne s'applique que lorsque l'achat est possible.

## Connexion et inscription

- **Créer un compte** : nom et prénom, numéro, mot de passe et acceptation des conditions (résumé consultable). Aucun code à attendre.
- **Se connecter** avec son numéro, quelle que soit son écriture (`+237 699…`, `699 00 11 22`…).
- **Mot de passe oublié** : l'application affiche le numéro WakaJam à biper (bouton « Biper maintenant »). L'appel est coupé tout de suite, donc gratuit. Dès que le bip est reçu, on choisit le nouveau mot de passe.
- **Mon compte → Vérifier** : même bip. C'est nécessaire pour être ajouté à la flotte de son employeur. Un paiement mobile money depuis son numéro vérifie aussi le compte.

Sur un serveur de démonstration (`BIP_SIMULATION=true`), un bouton permet de simuler le bip.
