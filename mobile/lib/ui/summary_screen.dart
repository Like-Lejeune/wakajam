import 'package:flutter/material.dart';

import '../domain/trip_stats.dart';
import 'common.dart';

/// Fin de trajet : ce qui s'est passé, calculé sur le téléphone.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, required this.axisName, required this.stats, required this.shared});

  final String axisName;
  final TripStats stats;

  /// Le trajet est envoyé à WakaJam (accord donné).
  final bool shared;

  static String duration(double seconds) {
    if (seconds < 59.5) return '${seconds.round()} s';
    final m = (seconds / 60).round();
    return m < 60 ? '$m min' : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
  }

  String get _message {
    if (stats.speedingEpisodes == 0) return 'Aucun excès de vitesse relevé. Belle conduite.';
    final n = stats.speedingEpisodes;
    return '$n excès de vitesse, ${duration(stats.overLimitS)} au total au-dessus de la limite.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Fin du trajet'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        children: [
          Text(axisName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          if (!stats.isMeaningful)
            const WakaCard(child: Text('Trajet trop court sur l\'axe pour un résumé.'))
          else ...[
            WakaCard(
              color: stats.speedingEpisodes == 0 ? theme.colorScheme.primaryContainer : theme.colorScheme.secondaryContainer,
              child: Row(
                children: [
                  Icon(stats.speedingEpisodes == 0 ? Icons.verified : Icons.speed),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_message, style: theme.textTheme.titleMedium)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              _tile(theme, 'Distance', '${(stats.distanceM / 1000).toStringAsFixed(stats.distanceM < 10000 ? 1 : 0).replaceAll('.', ',')} km'),
              const SizedBox(width: 12),
              _tile(theme, 'Conduite', duration(stats.drivingS)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _tile(theme, 'Moyenne', '${stats.averageSpeedKmh.round()} km/h'),
              const SizedBox(width: 12),
              _tile(theme, 'Maximum', '${stats.maxSpeedKmh.round()} km/h'),
            ]),
          ],
          const SizedBox(height: 12),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                if (stats.reportsSent > 0)
                  CheckRow(
                    state: CheckState.ok,
                    title: '${stats.reportsSent} signalement${stats.reportsSent > 1 ? 's' : ''} de votre part',
                    subtitle: 'Merci, les autres conducteurs en profitent.',
                  ),
                CheckRow(
                  state: CheckState.info,
                  title: shared ? 'Trajet partagé avec WakaJam' : 'Trajet non partagé',
                  subtitle: shared
                      ? 'Envoyé dès qu\'il y a du réseau. Réglable dans « Mon compte ».'
                      : 'Ce résumé reste sur votre téléphone.',
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Terminé'),
          ),
        ),
      ),
    );
  }

  Widget _tile(ThemeData theme, String label, String value) => Expanded(
        child: WakaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(value, style: theme.textTheme.titleLarge),
            ],
          ),
        ),
      );
}
