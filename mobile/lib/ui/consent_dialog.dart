import 'package:flutter/material.dart';

import '../app_services.dart';

/// Au premier départ, on demande l'accord pour partager les trajets. La réponse est gardée ;
/// elle se change dans « Mon compte ».
Future<void> ensureTripConsent(BuildContext context, AppServices s) async {
  var consent = await s.store.loadTelemetryConsent();
  if (consent == null && context.mounted) {
    consent = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('Aider à améliorer la carte ?'),
            content: const SingleChildScrollView(
              child: Text(
                'WakaJam peut enregistrer votre trajet, uniquement sur les axes de voyage et jamais en ville : '
                'position, vitesse, freinages et secousses. Ces données servent, regroupées, '
                'à repérer les dangers et à garder la carte à jour pour tous.\n\n'
                'Le guidage et les alertes fonctionnent pareil si vous refusez. '
                'Vous pouvez changer d\'avis dans « Mon compte ».',
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Non merci')),
              FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('J\'accepte')),
            ],
          ),
        ) ??
        false;
    await s.store.saveTelemetryConsent(consent);
    try {
      await s.api.putConsents(telemetry: consent);
    } catch (_) {
      // Sans réseau : le choix est gardé sur le téléphone et envoyé à la prochaine connexion.
    }
  }
  s.recorder.enabled = consent ?? false;
}
