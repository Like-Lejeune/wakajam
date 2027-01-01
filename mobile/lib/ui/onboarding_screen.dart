import 'package:flutter/material.dart';

import '../app_services.dart';
import '../services/gps_service.dart';
import 'common.dart';

/// Premier lancement : ce que fait WakaJam, puis les trois réglages sans lesquels le guidage ne tient pas
/// (position, batterie, voix). On peut tout passer ; l'écran reste accessible depuis « Mon compte ».
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.services, required this.onDone, this.initialPage = 0});

  final AppServices services;
  final void Function(BuildContext context) onDone;
  final int initialPage;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with WidgetsBindingObserver {
  late int _page = widget.initialPage;
  GpsStatus? _gps;
  bool? _french;
  bool _played = false;

  static const _count = 4;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Au retour des réglages du téléphone, on relit l'état.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    GpsStatus? gps;
    try {
      gps = await s.gps.status();
    } catch (_) {}
    final french = await s.voice.frenchAvailable();
    if (mounted) {
      setState(() {
        _gps = gps;
        _french = french;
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
        final r = await s.gps.request();
        if (mounted) setState(() => _gps = r);
    }
  }

  Future<void> _playVoice() async {
    await s.voice.init();
    s.voice.sayText('Bonjour, je suis votre guide WakaJam. Virage dangereux dans 300 mètres.', safety: true);
    if (mounted) setState(() => _played = true);
  }

  Future<void> _next() async {
    if (_page < _count - 1) {
      setState(() => _page++);
      return;
    }
    await s.store.saveOnboardingDone();
    if (mounted) widget.onDone(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: _page == 0 || _page == widget.initialPage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _page--);
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Étape ${_page + 1} sur $_count', style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: (_page + 1) / _count, borderRadius: BorderRadius.circular(4)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    children: switch (_page) {
                      0 => _welcome(theme),
                      1 => _position(theme),
                      2 => _battery(theme),
                      _ => _voice(theme),
                    },
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _next,
                  child: Text(_page == _count - 1 ? 'Terminer' : 'Continuer'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _head(ThemeData theme, IconData icon, String title, String text) => [
        Align(
          alignment: Alignment.centerLeft,
          child: CircleAvatar(
            radius: 34,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Icon(icon, size: 34, color: theme.colorScheme.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: 24),
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(text, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 24),
      ];

  List<Widget> _welcome(ThemeData theme) => [
        ..._head(theme, Icons.route, 'Votre guide sur les axes de voyage',
            'WakaJam vous parle pendant la route : limites de vitesse, virages dangereux, nids-de-poule, '
                'dangers signalés par les autres conducteurs.'),
        const WakaCard(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              CheckRow(state: CheckState.ok, title: 'Fonctionne sans internet', subtitle: 'Une fois l\'axe téléchargé.'),
              CheckRow(state: CheckState.ok, title: 'Vos yeux restent sur la route', subtitle: 'Tout est annoncé à voix haute.'),
              CheckRow(
                state: CheckState.info,
                title: 'Vous restez le conducteur',
                subtitle: 'Une information peut manquer. La route et les panneaux passent avant.',
              ),
            ],
          ),
        ),
      ];

  List<Widget> _position(ThemeData theme) => [
        ..._head(theme, Icons.my_location, 'Votre position',
            'WakaJam utilise la position du téléphone pendant le guidage, y compris écran éteint, pour annoncer '
                'les dangers au bon moment. Elle s\'arrête quand vous arrêtez le guidage. '
                'Vos trajets ne sont envoyés que si vous l\'acceptez.'),
        WakaCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: switch (_gps) {
            GpsStatus.ready => const CheckRow(state: CheckState.ok, title: 'Position autorisée'),
            GpsStatus.serviceOff => CheckRow(
                state: CheckState.problem,
                title: 'Localisation du téléphone coupée',
                action: 'Activer',
                onAction: _gpsAction,
              ),
            GpsStatus.blocked => CheckRow(
                state: CheckState.problem,
                title: 'Position refusée',
                subtitle: 'À autoriser dans les réglages de l\'application.',
                action: 'Réglages',
                onAction: _gpsAction,
              ),
            _ => CheckRow(
                state: CheckState.problem,
                title: 'Position à autoriser',
                subtitle: 'Choisissez « Position exacte » et « Lorsque vous utilisez l\'appli ».',
                action: 'Autoriser',
                onAction: _gpsAction,
              ),
          },
        ),
      ];

  List<Widget> _battery(ThemeData theme) => [
        ..._head(theme, Icons.battery_charging_full, 'La batterie',
            'Certains téléphones (Tecno, Infinix, Itel, Xiaomi…) coupent les applications quand l\'écran s\'éteint. '
                'Le guidage s\'arrêterait en pleine route.'),
        WakaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('1. Touchez « Ouvrir les réglages ».'),
              const SizedBox(height: 8),
              const Text('2. Entrez dans « Batterie ».'),
              const SizedBox(height: 8),
              const Text('3. Choisissez « Sans restriction ».'),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: s.gps.openAppSettings, child: const Text('Ouvrir les réglages')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text('En voyage, gardez aussi le téléphone branché : le GPS consomme.', style: theme.textTheme.bodyMedium),
      ];

  List<Widget> _voice(ThemeData theme) => [
        ..._head(theme, Icons.volume_up, 'La voix',
            'Montez le volume du téléphone, ou connectez-le à la voiture, puis écoutez le guide.'),
        WakaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _playVoice,
                icon: const Icon(Icons.play_arrow),
                label: Text(_played ? 'Réécouter' : 'Écouter le guide'),
              ),
              if (_french == false || _played) ...[
                const SizedBox(height: 12),
                Text(
                  _french == false
                      ? 'Aucune voix française trouvée. Installez-la dans les réglages du téléphone : '
                          'cherchez « Synthèse vocale », puis « Installer les données vocales », « Français ».'
                      : 'Rien entendu ? Montez le volume des médias, puis vérifiez « Synthèse vocale » dans les réglages du téléphone.',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
      ];
}
