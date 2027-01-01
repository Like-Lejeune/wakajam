import 'package:flutter/material.dart';

import '../app_services.dart';
import '../data/api_client.dart';
import '../data/local_store.dart';
import '../domain/models.dart';
import 'account_screen.dart';
import 'common.dart';
import 'login_screen.dart';
import 'offers_screen.dart';
import 'onboarding_screen.dart';
import 'prepare_screen.dart';

/// Accueil : « où allez-vous ? ». Choix de l'axe, téléchargement hors ligne, accès au compte.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<AxisSummary> _remote = [];
  Map<int, DownloadedAxis> _local = {};
  bool _loading = true;
  bool _offline = false;
  final Set<int> _downloading = {};
  Account? _account;

  /// La version gratuite garde un axe hors ligne. La limite ne s'applique que si l'achat est réellement possible.
  bool _oneAxisOnly = false;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    _local = await s.store.downloaded();
    if (mounted) setState(() {});
    try {
      _remote = await s.api.listAxes();
      _offline = false;
      await _syncAccount();
    } catch (_) {
      _offline = true;
      // Jeton refusé par le serveur (compte supprimé, session expirée) : retour à la connexion
      if (await s.auth.token() == null) {
        if (mounted) openLogin(context, s);
        return;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Le réseau est là : on aligne les choix du compte et du téléphone, puis on envoie ce qui attend.
  Future<void> _syncAccount() async {
    try {
      _account = await s.api.me();
      var consent = await s.store.loadTelemetryConsent();
      if (consent == null) {
        // Nouveau téléphone : un accord déjà donné sur le compte reste valable
        if ((await s.api.consents()).telemetry) {
          consent = true;
          await s.store.saveTelemetryConsent(true);
        }
      } else {
        await s.api.putConsents(telemetry: consent);
      }
      s.recorder.enabled = consent ?? false;
      if (!await s.store.hasPrefs()) await s.store.savePrefs(await s.api.getPreferences());
      if (s.paymentsOpen) {
        final open = (await s.api.paymentProviders()).isNotEmpty;
        _oneAxisOnly = open && !(await s.api.entitlements()).contains('hors_ligne_tous_axes');
      }
    } catch (_) {}
    s.recorder.flush();
  }

  Future<void> _download(AxisSummary axis) async {
    final others = _local.values.where((d) => d.axisId != axis.id).toList();
    if (_oneAxisOnly && others.isNotEmpty && !_local.containsKey(axis.id)) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Un axe hors ligne en gratuit'),
          content: Text(
            'Le guidage et les alertes sont gratuits sur tous les axes. La version gratuite garde un seul axe '
            'à la fois sur le téléphone : ${others.map((o) => o.name).join(', ')}.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop('remplacer'), child: const Text('Remplacer')),
            FilledButton(onPressed: () => Navigator.of(context).pop('offres'), child: const Text('Voir le Premium')),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'offres') {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OffersScreen(services: s)));
        return _refresh();
      }
    } else {
      others.clear();
    }
    setState(() => _downloading.add(axis.id));
    try {
      final json = await s.api.fetchPackageJson(axis.id, sinceVersion: _local[axis.id]?.version);
      if (json != null) await s.store.savePackage(json);
      for (final o in others) {
        await s.store.removePackage(o.axisId); // seulement une fois le nouvel axe enregistré
      }
      _local = await s.store.downloaded();
      _toast(json == null ? 'Déjà à jour' : 'Axe prêt, même sans internet');
    } catch (e) {
      _toast(errorText(e));
    } finally {
      if (mounted) setState(() => _downloading.remove(axis.id));
    }
  }

  Future<void> _open(int axisId) async {
    final pkg = await s.store.loadPackage(axisId);
    if (pkg == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PrepareScreen(services: s, pkg: pkg)));
    if (mounted) _refresh();
  }

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Axes connus : ceux du serveur, plus ceux téléchargés (utile hors connexion). Les axes prêts d'abord.
    final byId = {for (final a in _remote) a.id: a};
    final ids = {...byId.keys, ..._local.keys}.toList()
      ..sort((a, b) {
        final ready = (_local.containsKey(b) ? 1 : 0) - (_local.containsKey(a) ? 1 : 0);
        return ready != 0 ? ready : a.compareTo(b);
      });
    final first = _account?.fullName?.split(' ').first;

    return Scaffold(
      appBar: AppBar(
        title: const Text('WakaJam'),
        actions: [
          IconButton(
            tooltip: 'Mon compte',
            icon: const Icon(Icons.account_circle),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AccountScreen(services: s)));
              if (mounted) _refresh();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            if (first != null) Text('Bonjour $first', style: theme.textTheme.bodyLarge),
            Text('Où allez-vous ?', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            if (_offline) ...[
              const WakaCard(
                padding: EdgeInsets.zero,
                child: CheckRow(
                  state: CheckState.info,
                  title: 'Pas de connexion',
                  subtitle: 'Les axes déjà téléchargés fonctionnent normalement.',
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_loading && ids.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            if (!_loading && ids.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Aucun axe disponible pour le moment. Tirez vers le bas pour actualiser.'),
              ),
            for (final id in ids) ...[
              _axisCard(theme, id, byId[id], _local[id]),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  Widget _axisCard(ThemeData theme, int id, AxisSummary? remote, DownloadedAxis? local) {
    final name = remote?.name ?? local?.name ?? 'Axe $id';
    final outdated = remote != null && local != null && remote.packageVersion != local.version;
    final busy = _downloading.contains(id);
    final km = remote?.lengthM == null ? null : '${(remote!.lengthM! / 1000).round()} km';
    final status = local == null ? 'À télécharger avant le départ' : (outdated ? 'Mise à jour disponible' : 'Prêt sans internet');
    return WakaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                local == null ? Icons.cloud_download_outlined : (outdated ? Icons.update : Icons.check_circle),
                size: 18,
                color: local != null && !outdated ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(child: Text([status, if (km != null) km].join(' · '), style: theme.textTheme.bodyMedium)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (local != null)
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => _open(id),
                    icon: const Icon(Icons.route),
                    label: const Text('Préparer le trajet'),
                  ),
                ),
              if (remote != null && (local == null || outdated)) ...[
                if (local != null) const SizedBox(width: 8),
                if (local == null)
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: busy ? null : () => _download(remote),
                      icon: busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download),
                      label: Text(busy ? 'Téléchargement…' : 'Télécharger'),
                    ),
                  )
                else
                  IconButton.filledTonal(
                    tooltip: 'Mettre à jour',
                    onPressed: busy ? null : () => _download(remote),
                    icon: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.update),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Après connexion : préparation du téléphone la première fois, puis l'accueil. Pas de retour vers la connexion.
Future<void> openHome(BuildContext context, AppServices services) async {
  final ready = await services.store.onboardingDone();
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(
      builder: (_) => ready
          ? HomeScreen(services: services)
          : OnboardingScreen(services: services, onDone: (c) => openHome(c, services)),
    ),
    (_) => false,
  );
}

void openLogin(BuildContext context, AppServices services) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => LoginScreen(api: services.api, onSignedIn: (c) => openHome(c, services))),
    (_) => false,
  );
}
