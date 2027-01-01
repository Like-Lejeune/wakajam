# WakaJam — passerelle de bip (Android)

Un téléphone Android (10 ou plus) qui porte la puce du numéro WakaJam. Quand un utilisateur vérifie son numéro, il « bipe » ce numéro :

- la passerelle rejette l'appel avant la sonnerie, donc l'appelant ne paie rien ;
- elle envoie le numéro appelant au serveur (`POST /passerelle/appels`) ;
- le serveur confirme la vérification en attente pour ce numéro.

Si le réseau manque, l'envoi est réessayé automatiquement (WorkManager).

## Installer

1. Télécharger l'APK : sur GitHub, onglet **Actions**, workflow « Passerelle de bip (Android) », dernier passage réussi, fichier `wakajam-passerelle-apk`. Ou bien le compiler : `gradle :app:assembleDebug` (JDK 17, SDK Android).
2. L'installer sur le téléphone de la passerelle (autoriser les sources inconnues).
3. Dans l'application :
   - saisir l'adresse du serveur et le jeton, qui doit être identique au `BIP_GATEWAY_TOKEN` du serveur ;
   - toucher **Enregistrer et tester la connexion** ;
   - toucher **Activer le filtrage des appels** et accepter.
4. Sur le serveur, mettre `BIP_NUMBER` au numéro de cette puce, par exemple `690000000`.

## Conseils

- Utiliser une puce dédiée : tous les appels qu'elle reçoit sont rejetés.
- Garder le téléphone branché, connecté (wifi ou données) et exclu de l'optimisation de la batterie pour cette application.
- Le journal affiché dans l'application montre les derniers bips. Les numéros y sont masqués en partie.
- Pour plus tard : une deuxième passerelle sur un autre opérateur (MTN et Orange), pour la redondance.
