import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/models.dart';
import '../domain/voice_prefs.dart';
import '../services/trip_controller.dart';
import 'theme.dart';

/// Écran de conduite : gros chiffres, peu d'interactions.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key, required this.services, required this.pkg, required this.prefs});

  final AppServices services;
  final AxisPackage pkg;
  final VoicePrefs prefs;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  late final TripController _trip = TripController(
    pkg: widget.pkg,
    prefs: widget.prefs,
    voice: widget.services.voice,
    api: widget.services.api,
    recorder: widget.services.recorder,
  );

  @override
  void dispose() {
    _trip.dispose(); // coupe le GPS et la voix, termine le trajet
    super.dispose();
  }

  Future<void> _openReportSheet() async {
    final choice = await showModalBottomSheet<QuickReport>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Que voulez-vous signaler ?')),
            for (final r in QuickReport.all)
              ListTile(
                leading: const Icon(Icons.report_outlined),
                title: Text(r.label),
                onTap: () => Navigator.of(context).pop(r),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    final ok = await _trip.report(choice);
    if (mounted && ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${choice.label} signalé. Envoi dès que le réseau le permet.')),
      );
    }
  }

  /// Au premier départ, on demande l'accord pour partager les trajets. La réponse est gardée.
  Future<void> _ensureConsentAsked() async {
    final s = widget.services;
    var consent = await s.store.loadTelemetryConsent();
    if (consent == null && mounted) {
      consent = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: const Text('Aider à améliorer la carte ?'),
              content: const Text(
                'WakaJam peut enregistrer votre trajet, uniquement sur les axes de voyage et jamais en ville : '
                'position, vitesse, freinages et secousses. Ces données servent, regroupées et rendues anonymes, '
                'à repérer les dangers et à garder la carte à jour pour tous.\n\n'
                'Le guidage et les alertes fonctionnent pareil si vous refusez. '
                'Vous pouvez changer d\'avis dans les préférences.',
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

  Future<void> _toggle() async {
    try {
      if (_trip.running) {
        await _trip.stop();
      } else {
        await _ensureConsentAsked();
        await _trip.start();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _dirLabel(TravelDirection d) => switch (d) {
        TravelDirection.forward => 'Sens aller',
        TravelDirection.backward => 'Sens retour',
        TravelDirection.unknown => 'Sens en cours de détection',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.pkg.axisName)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _trip,
          builder: (context, _) {
            final t = _trip;
            final pkText = t.pk == null ? '—' : (t.pk! / 1000).toStringAsFixed(1).replaceAll('.', ',');
            final over = t.currentLimit != null && t.speedKmh > t.currentLimit! + 5;
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Column(children: [
                        Text(t.speedKmh.round().toString(),
                            style: theme.textTheme.displayLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: over ? theme.colorScheme.error : null,
                            )),
                        const Text('km/h'),
                      ]),
                      _LimitSign(limit: t.currentLimit),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    !t.running
                        ? 'Guidage arrêté'
                        : (t.onAxis
                            ? 'Sur l\'axe · PK $pkText · ${_dirLabel(t.direction)}'
                            : 'Hors de l\'axe${t.distanceToAxisM != null ? ' (${t.distanceToAxisM!.round()} m)' : ''}'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (t.accuracyM != null)
                    Text('Précision GPS : ${t.accuracyM!.round()} m',
                        textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 16),
                  Expanded(
                    child: Card(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            t.lastAlert ?? 'Les annonces apparaîtront ici.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (t.pendingConfirmation != null) ...[
                    const SizedBox(height: 12),
                    Card(
                      color: theme.colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Text('Le signalement que vous venez de passer est-il toujours là ?',
                                textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FilledButton(
                                  onPressed: () => t.answerConfirmation(true),
                                  child: const Text('Oui, toujours là'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () => t.answerConfirmation(false),
                                  child: const Text('Non, plus là'),
                                ),
                                IconButton(
                                  tooltip: 'Ignorer',
                                  onPressed: t.dismissConfirmation,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: t.running && t.onAxis ? _openReportSheet : null,
                        icon: const Icon(Icons.campaign),
                        label: const Text('Signaler'),
                      ),
                      OutlinedButton.icon(
                        onPressed: t.running ? widget.services.voice.repeatLast : null,
                        icon: const Icon(Icons.replay),
                        label: const Text('Répéter'),
                      ),
                      OutlinedButton.icon(
                        onPressed: t.running ? t.askNextHazard : null,
                        icon: const Icon(Icons.warning_amber),
                        label: const Text('Prochain danger'),
                      ),
                      OutlinedButton.icon(
                        onPressed: t.running ? t.askCurrentLimit : null,
                        icon: const Icon(Icons.speed),
                        label: const Text('Limite ici'),
                      ),
                      OutlinedButton.icon(
                        onPressed: t.running
                            ? () {
                                widget.services.voice.muteFor(const Duration(minutes: 10));
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                                  content: Text('Silence 10 minutes (les dangers restent annoncés)'),
                                ));
                              }
                            : null,
                        icon: const Icon(Icons.volume_off),
                        label: const Text('Silence 10 min'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    onPressed: _toggle,
                    icon: Icon(t.running ? Icons.stop : Icons.play_arrow),
                    label: Text(t.running ? 'Arrêter le guidage' : 'Démarrer le guidage'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LimitSign extends StatelessWidget {
  const _LimitSign({required this.limit});

  final int? limit;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: WakaColors.laterite, width: 10),
      ),
      alignment: Alignment.center,
      child: Text(
        limit?.toString() ?? '?',
        style: const TextStyle(fontFamily: 'Sora', fontSize: 32, fontWeight: FontWeight.w800, color: WakaColors.asphalte),
      ),
    );
  }
}
