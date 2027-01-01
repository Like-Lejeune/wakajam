import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/alert_engine.dart';
import '../domain/axis_ends.dart';
import '../domain/models.dart';
import '../domain/phrases.dart';
import '../services/gps_service.dart';
import 'common.dart';
import 'consent_dialog.dart';
import 'drive_screen.dart';

/// Avant le départ : le sens, l'état du GPS, les dangers du moment, puis « Démarrer ».
class PrepareScreen extends StatefulWidget {
  const PrepareScreen({super.key, required this.services, required this.pkg});

  final AppServices services;
  final AxisPackage pkg;

  @override
  State<PrepareScreen> createState() => _PrepareScreenState();
}

class _PrepareScreenState extends State<PrepareScreen> with WidgetsBindingObserver {
  TravelDirection _direction = TravelDirection.unknown;
  GpsStatus? _gps;
  bool _locating = false;
  double? _accuracyM;
  List<RoadAnnotation>? _live;
  bool _liveFailed = false;
  bool _starting = false;

  AppServices get s => widget.services;
  AxisPackage get pkg => widget.pkg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkGps();
    _loadLive();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _gps != GpsStatus.ready) _checkGps();
  }

  Future<void> _checkGps({bool ask = false}) async {
    if (_locating) return;
    GpsStatus? st;
    try {
      st = ask ? await s.gps.request() : await s.gps.status();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _gps = st;
      _locating = st == GpsStatus.ready;
    });
    if (st != GpsStatus.ready) return;
    final acc = await s.gps.currentAccuracyM();
    if (mounted) {
      setState(() {
        _accuracyM = acc;
        _locating = false;
      });
    }
  }

  Future<void> _gpsAction() async {
    switch (_gps) {
      case GpsStatus.serviceOff:
        await s.gps.openLocationSettings();
      case GpsStatus.blocked:
        await s.gps.openAppSettings();
      default:
        await _checkGps(ask: true);
    }
  }

  Future<void> _loadLive() async {
    try {
      final reports = await s.api.activeReports(pkg.axisId);
      final live = [
        for (final r in reports)
          if (RoadAnnotation.fromReport(r) case final a?) a,
      ]..sort((a, b) => a.pk.compareTo(b.pk));
      if (mounted) setState(() => _live = live);
    } catch (_) {
      if (mounted) setState(() => _liveFailed = true);
    }
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    await ensureTripConsent(context, s);
    final prefs = await s.store.loadPrefs();
    if (!mounted) return;
    setState(() => _starting = false);
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => DriveScreen(services: s, pkg: pkg, prefs: prefs, direction: _direction, autoStart: true),
    ));
  }

  Widget _gpsRow() {
    if (_gps == null) return const CheckRow(state: CheckState.waiting, title: 'GPS');
    return switch (_gps!) {
      GpsStatus.serviceOff => CheckRow(
          state: CheckState.problem, title: 'Localisation coupée', action: 'Activer', onAction: _gpsAction),
      GpsStatus.notAllowed => CheckRow(
          state: CheckState.problem, title: 'Position à autoriser', action: 'Autoriser', onAction: _gpsAction),
      GpsStatus.blocked => CheckRow(
          state: CheckState.problem, title: 'Position refusée', action: 'Réglages', onAction: _gpsAction),
      GpsStatus.ready when _locating =>
        const CheckRow(state: CheckState.waiting, title: 'Recherche du GPS…', subtitle: 'Mieux à ciel ouvert.'),
      GpsStatus.ready when _accuracyM == null => CheckRow(
          state: CheckState.info,
          title: 'GPS pas encore trouvé',
          subtitle: 'Placez-vous à ciel ouvert. Vous pouvez démarrer, il se calera en route.',
          action: 'Réessayer',
          onAction: _checkGps),
      GpsStatus.ready => CheckRow(
          state: _accuracyM! <= 50 ? CheckState.ok : CheckState.info,
          title: _accuracyM! <= 50 ? 'GPS prêt' : 'GPS encore imprécis',
          subtitle: 'Précision : ${_accuracyM!.round()} m'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ends = axisEnds(pkg.axisName);
    final known = pkg.annotations.where((a) => AlertEngine.hazardCategories.contains(a.category)).length;
    final live = _live;
    return Scaffold(
      appBar: AppBar(title: const Text('Préparer le trajet')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
        children: [
          Text(pkg.axisName, style: theme.textTheme.titleLarge),
          Text('${(pkg.lengthM / 1000).round()} km', style: theme.textTheme.bodyMedium),
          const SectionTitle('Votre direction'),
          WakaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _dir(TravelDirection.forward, ends == null ? 'Sens aller' : 'Vers ${ends.to}'),
                const Divider(height: 1),
                _dir(TravelDirection.backward, ends == null ? 'Sens retour' : 'Vers ${ends.from}'),
              ],
            ),
          ),
          const SectionTitle('Avant de partir'),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _gpsRow(),
                const CheckRow(state: CheckState.ok, title: 'Axe sur le téléphone', subtitle: 'Le guidage marche sans internet.'),
              ],
            ),
          ),
          const SectionTitle('Sur la route'),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                CheckRow(
                  state: CheckState.info,
                  title: known == 0 ? 'Aucun danger relevé sur la carte' : '$known danger${known > 1 ? 's' : ''} sur la carte',
                ),
                if (live == null && !_liveFailed)
                  const CheckRow(state: CheckState.waiting, title: 'Signalements des conducteurs…')
                else if (live == null)
                  const CheckRow(
                      state: CheckState.info,
                      title: 'Signalements indisponibles sans internet',
                      subtitle: 'Ils arriveront en route dès qu\'il y a du réseau.')
                else if (live.isEmpty)
                  const CheckRow(state: CheckState.ok, title: 'Aucun signalement en cours')
                else ...[
                  CheckRow(
                    state: CheckState.problem,
                    title: '${live.length} signalement${live.length > 1 ? 's' : ''} en cours',
                    subtitle: [
                      for (final a in live.take(3)) '${Phrases.shortLabel(a)} · PK ${(a.pk / 1000).round()}',
                      if (live.length > 3) 'et ${live.length - 3} de plus',
                    ].join('\n'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: _starting ? null : _start,
            icon: const Icon(Icons.navigation),
            label: const Text('Démarrer'),
          ),
        ),
      ),
    );
  }

  Widget _dir(TravelDirection d, String label) {
    final on = _direction == d;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: on,
      child: ListTile(
        title: Text(label, style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
        leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, color: on ? scheme.primary : null),
        // Toucher à nouveau retire le choix : le GPS trouvera le sens tout seul
        onTap: () => setState(() => _direction = on ? TravelDirection.unknown : d),
      ),
    );
  }
}
