import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/axis_ends.dart';
import '../domain/models.dart';
import '../domain/voice_prefs.dart';
import '../services/trip_controller.dart';
import '../domain/phrases.dart';
import 'consent_dialog.dart';
import 'road_view.dart';
import 'summary_screen.dart';
import 'theme.dart';

/// Écran de conduite : gros chiffres, peu d'interactions.
class DriveScreen extends StatefulWidget {
  const DriveScreen({
    super.key,
    required this.services,
    required this.pkg,
    required this.prefs,
    this.direction = TravelDirection.unknown,
    this.autoStart = false,
  });

  final AppServices services;
  final AxisPackage pkg;
  final VoicePrefs prefs;

  /// Sens choisi à la préparation du trajet.
  final TravelDirection direction;
  final bool autoStart;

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
    plannedDirection: widget.direction,
  );

  /// Vue route (par défaut) ou vue simple ; le choix est gardé sur le téléphone.
  bool _roadView = true;

  /// Une annonce reste affichée ce temps-là sur la vue route.
  static const Duration alertShownFor = Duration(seconds: 12);

  @override
  void initState() {
    super.initState();
    widget.services.store.loadDriveView().then((v) {
      if (mounted) setState(() => _roadView = v != 'simple');
    });
    if (widget.autoStart) WidgetsBinding.instance.addPostFrameCallback((_) => _toggle());
  }

  void _switchView() {
    setState(() => _roadView = !_roadView);
    widget.services.store.saveDriveView(_roadView ? 'route' : 'simple');
  }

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

  Future<void> _toggle() async {
    try {
      if (_trip.running) {
        await _finish();
      } else {
        await ensureTripConsent(context, widget.services);
        if (!mounted) return;
        await _trip.start();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Arrête le guidage et montre le résumé.
  Future<void> _finish() async {
    await _trip.stop();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => SummaryScreen(
        axisName: widget.pkg.axisName,
        stats: _trip.stats,
        shared: widget.services.recorder.enabled,
      ),
    ));
  }

  /// Retour arrière pendant le guidage : on confirme, pour ne pas le couper par erreur en route.
  Future<void> _confirmLeave() async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Arrêter le guidage ?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Continuer la route')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Arrêter')),
        ],
      ),
    );
    if (stop == true && mounted) await _finish();
  }

  Widget _guard(Widget child) => ListenableBuilder(
        listenable: _trip,
        child: child,
        builder: (context, child) => PopScope(
          canPop: !_trip.running,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: child!,
        ),
      );

  String _dirLabel(TravelDirection d) {
    final ends = axisEnds(widget.pkg.axisName);
    return switch (d) {
      TravelDirection.forward => ends == null ? 'Sens aller' : 'Vers ${ends.to}',
      TravelDirection.backward => ends == null ? 'Sens retour' : 'Vers ${ends.from}',
      TravelDirection.unknown => 'Sens en cours de détection',
    };
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: _trip,
      builder: (context, _) => _roadView ? _roadBody(context) : SafeArea(child: _simpleBody(context)),
    );
    final appBar = AppBar(
      title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(widget.pkg.axisName)),
      actions: [
        IconButton(
          tooltip: _roadView ? 'Vue simple' : 'Vue route',
          onPressed: _switchView,
          icon: Icon(_roadView ? Icons.view_agenda_outlined : Icons.add_road),
        ),
      ],
    );
    if (!_roadView) return _guard(Scaffold(appBar: appBar, body: body));
    // La vue route est toujours sombre, de jour comme de nuit : moins d'éblouissement au volant.
    return _guard(Theme(
      data: buildWakaTheme(Brightness.dark),
      child: Scaffold(backgroundColor: const Color(0xFF0B0F0E), appBar: appBar, body: body),
    ));
  }

  String _statusLine(TripController t) {
    if (!t.running) return 'Guidage arrêté';
    if (t.distanceToAxisM == null) return 'Recherche du GPS…';
    if (!t.onAxis) {
      return 'Hors de l\'axe${t.distanceToAxisM != null ? ' (${t.distanceToAxisM!.round()} m)' : ''} · guidage en pause';
    }
    final pkText = t.pk == null ? '—' : (t.pk! / 1000).toStringAsFixed(1).replaceAll('.', ',');
    return 'PK $pkText · ${_dirLabel(t.direction)}';
  }

  Widget _roadBody(BuildContext context) {
    final theme = Theme.of(context);
    final t = _trip;
    final over = t.currentLimit != null && t.speedKmh > t.currentLimit! + 5;
    final alertAt = t.lastAlertAt;
    final showAlert = t.lastAlert != null && alertAt != null && DateTime.now().difference(alertAt) < alertShownFor;
    final next = t.nextHazard;
    return Stack(
      children: [
        Positioned.fill(
          child: RoadView(
            active: t.running && t.onAxis,
            pk: t.pk,
            pkAt: t.pkAt,
            speedKmh: t.speedKmh,
            direction: t.direction,
            items: t.scene,
            bendDeg: t.bendDeg,
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Panel(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(_statusLine(t),
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                      if (t.accuracyM != null)
                        Text('GPS ${t.accuracyM!.round()} m', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (showAlert) ...[
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(color: WakaColors.balise, borderRadius: BorderRadius.circular(18)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.volume_up, color: WakaColors.asphalte),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            t.lastAlert!,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: WakaColors.asphalte,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (t.pendingConfirmation != null) ...[
                  const SizedBox(height: 8),
                  _Panel(
                    child: Column(
                      children: [
                        Text('Le signalement que vous venez de passer est-il toujours là ?',
                            textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton(onPressed: () => t.answerConfirmation(true), child: const Text('Oui')),
                            const SizedBox(width: 8),
                            OutlinedButton(onPressed: () => t.answerConfirmation(false), child: const Text('Non, plus là')),
                            IconButton(tooltip: 'Ignorer', onPressed: t.dismissConfirmation, icon: const Icon(Icons.close)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                if (t.running)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _RoundAction(icon: Icons.replay, label: 'Répéter', onPressed: widget.services.voice.repeatLast),
                        _RoundAction(icon: Icons.warning_amber, label: 'Prochain danger', onPressed: t.askNextHazard),
                        _RoundAction(icon: Icons.speed, label: 'Limite ici', onPressed: t.askCurrentLimit),
                        _RoundAction(
                          icon: Icons.volume_off,
                          label: 'Silence 10 minutes',
                          onPressed: () {
                            widget.services.voice.muteFor(const Duration(minutes: 10));
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text('Silence 10 minutes (les dangers restent annoncés)'),
                            ));
                          },
                        ),
                      ],
                    ),
                  ),
                _Panel(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            t.speedKmh.round().toString(),
                            style: const TextStyle(fontFamily: 'Sora', fontSize: 40, fontWeight: FontWeight.w800, height: 1)
                                .copyWith(color: over ? WakaColors.balise : WakaColors.brume),
                          ),
                          Text('km/h', style: theme.textTheme.bodySmall),
                        ],
                      ),
                      const SizedBox(width: 12),
                      _LimitSign(limit: t.currentLimit, size: 54),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Prochain danger', style: theme.textTheme.bodySmall),
                            Text(
                              next == null ? 'Aucun dans les 10 km' : Phrases.shortLabel(next.annotation),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (next != null)
                              Text('dans ${Phrases.shortDistance(next.distanceM)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: WakaColors.balise,
                                    fontWeight: FontWeight.w600,
                                  )),
                          ],
                        ),
                      ),
                      IconButton.filled(
                        tooltip: 'Signaler',
                        style: IconButton.styleFrom(
                          backgroundColor: WakaColors.laterite,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(52, 52),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: t.running && t.onAxis ? _openReportSheet : null,
                        icon: const Icon(Icons.campaign),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _toggle,
                  icon: Icon(t.running ? Icons.stop : Icons.play_arrow),
                  label: Text(t.running ? 'Arrêter le guidage' : 'Démarrer le guidage'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _simpleBody(BuildContext context) {
    final theme = Theme.of(context);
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
  }
}

/// Bandeau sombre posé sur la vue route.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xEE0B0F0E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2A312F)),
      ),
      padding: padding,
      child: child,
    );
  }
}

/// Bouton rond d'action secondaire (icône + info-bulle), zone tactile de 48 px.
class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: IconButton.filledTonal(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xEE0B0F0E),
          foregroundColor: WakaColors.brume,
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: Color(0xFF2A312F)),
        ),
        icon: Icon(icon),
      ),
    );
  }
}

class _LimitSign extends StatelessWidget {
  const _LimitSign({required this.limit, this.size = 96});

  final int? limit;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: WakaColors.laterite, width: size * 0.1),
      ),
      alignment: Alignment.center,
      child: Text(
        limit?.toString() ?? '?',
        style: TextStyle(fontFamily: 'Sora', fontSize: size / 3, fontWeight: FontWeight.w800, color: WakaColors.asphalte),
      ),
    );
  }
}
