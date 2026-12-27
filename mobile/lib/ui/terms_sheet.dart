import 'package:flutter/material.dart';

/// Résumé des conditions d'utilisation montré à l'inscription.
/// Brouillon : le texte complet doit être validé (mentions légales, protection des données) avant la sortie.
Future<void> showTermsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          Text('Conditions d\'utilisation', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Résumé — version 2027-01', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          for (final (title, body) in _points) ...[
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(body),
            const SizedBox(height: 14),
          ],
          const Text('Questions, suppression du compte : contact@psikalab.space'),
        ],
      ),
    ),
  );
}

const _points = [
  (
    'Une aide, pas un pilote',
    'WakaJam annonce les limitations, les dangers et les panneaux relevés sur les axes. Le conducteur reste '
        'responsable de sa conduite et du respect du code de la route. Une information peut manquer ou être dépassée.',
  ),
  (
    'Votre compte',
    'Nous gardons votre nom et votre numéro de téléphone, vérifié par SMS, pour vous identifier et rattacher votre '
        'compte à une flotte si votre employeur vous y ajoute. Votre mot de passe est stocké chiffré.',
  ),
  (
    'Vos trajets',
    'La trace de vos trajets sur les axes n\'est envoyée que si vous l\'acceptez, au premier départ. Elle sert à '
        'améliorer la carte, sous forme agrégée. Vous pouvez retirer cet accord dans les réglages.',
  ),
  (
    'Votre score de conduite',
    'Il n\'est partagé avec votre employeur ou un assureur que si vous l\'acceptez, et vous pouvez revenir dessus.',
  ),
  (
    'Utilisation au volant',
    'Réglez l\'application avant de partir. Les annonces sont vocales pour que vous gardiez les yeux sur la route.',
  ),
];
