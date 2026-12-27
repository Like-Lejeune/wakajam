import 'package:flutter/material.dart';

import '../app_services.dart';
import '../data/api_client.dart';
import '../data/local_store.dart';
import '../domain/models.dart';
import 'drive_screen.dart';
import 'login_screen.dart';
import 'preferences_screen.dart';
import 'verify_phone_screen.dart';

/// Liste des axes : téléchargement des paquets hors ligne et départ.
class AxesScreen extends StatefulWidget {
  const AxesScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<AxesScreen> createState() => _AxesScreenState();
}

class _AxesScreenState extends State<AxesScreen> {
  List<AxisSummary> _remote = [];
  Map<int, DownloadedAxis> _local = {};
  bool _loading = true;
  bool _offline = false;
  final Set<int> _downloading = {};
  Account? _account;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    _local = await s.store.downloaded();
    try {
      _remote = await s.api.listAxes();
      _offline = false;
      // Le réseau est là : on synchronise le choix de partage, puis on envoie ce qui attend
      final consent = await s.store.loadTelemetryConsent();
      s.recorder.enabled = consent ?? false;
      if (consent != null) {
        try {
          await s.api.putConsents(telemetry: consent);
        } catch (_) {}
      }
      s.recorder.flush();
      try {
        _account = await s.api.me();
      } catch (_) {}
    } catch (e) {
      _offline = true;
      if (await s.auth.token() == null && mounted) return _logout();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _download(int axisId) async {
    setState(() => _downloading.add(axisId));
    try {
      final json = await s.api.fetchPackageJson(axisId, sinceVersion: _local[axisId]?.version);
      if (json != null) await s.store.savePackage(json);
      _local = await s.store.downloaded();
      _toast(json == null ? 'Déjà à jour' : 'Axe téléchargé pour le hors ligne');
    } catch (e) {
      _toast('Échec du téléchargement : $e');
    } finally {
      if (mounted) setState(() => _downloading.remove(axisId));
    }
  }

  Future<void> _open(int axisId) async {
    final pkg = await s.store.loadPackage(axisId);
    if (pkg == null || !mounted) return;
    final prefs = await s.store.loadPrefs();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => DriveScreen(services: s, pkg: pkg, prefs: prefs),
    ));
  }

  Future<void> _logout() async {
    await s.auth.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(api: s.api, onSignedIn: (c) => openHome(c, s))),
      (_) => false,
    );
  }

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // Axes connus : ceux du serveur, plus ceux téléchargés (utile hors connexion).
    final ids = {..._remote.map((a) => a.id), ..._local.keys}.toList()..sort();
    final byId = {for (final a in _remote) a.id: a};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Axes de voyage'),
        actions: [
          IconButton(
            tooltip: 'Préférences vocales',
            icon: const Icon(Icons.record_voice_over),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => PreferencesScreen(services: s)),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Menu',
            onSelected: (v) async {
              if (v == 'verifier') {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => VerifyPhoneScreen(api: s.api)),
                );
                _refresh();
              } else if (v == 'deconnexion') {
                _logout();
              }
            },
            itemBuilder: (_) => [
              if (_account != null)
                PopupMenuItem(
                  enabled: false,
                  child: Text('${_account!.fullName ?? ''}\n${_account!.phone}'.trim()),
                ),
              PopupMenuItem(
                value: 'verifier',
                enabled: _account?.phoneVerified != true,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_account?.phoneVerified == true ? Icons.verified : Icons.phone_callback_outlined),
                  title: Text(_account?.phoneVerified == true ? 'Numéro vérifié' : 'Vérifier mon numéro'),
                ),
              ),
              const PopupMenuItem(
                value: 'deconnexion',
                child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.logout), title: Text('Déconnexion')),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                children: [
                  if (_offline)
                    const ListTile(
                      leading: Icon(Icons.cloud_off),
                      title: Text('Hors connexion : seuls les axes téléchargés sont disponibles.'),
                    ),
                  if (ids.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucun axe disponible pour le moment.'),
                    ),
                  for (final id in ids) _tile(id, byId[id], _local[id]),
                ],
              ),
      ),
    );
  }

  Widget _tile(int id, AxisSummary? remote, DownloadedAxis? local) {
    final name = remote?.name ?? local?.name ?? 'Axe $id';
    final km = remote?.lengthM != null ? '${(remote!.lengthM! / 1000).toStringAsFixed(1)} km' : '';
    final outdated = remote != null && local != null && remote.packageVersion != local.version;
    final status = local == null
        ? 'Non téléchargé'
        : (outdated ? 'Mise à jour disponible' : 'Prêt hors ligne');
    final busy = _downloading.contains(id);

    return ListTile(
      title: Text(name),
      subtitle: Text([km, status].where((e) => e.isNotEmpty).join(' · ')),
      onTap: local == null ? null : () => _open(id),
      trailing: busy
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : IconButton(
              tooltip: 'Télécharger',
              icon: Icon(local == null || outdated ? Icons.download : Icons.check_circle),
              onPressed: remote == null ? null : () => _download(id),
            ),
    );
  }
}

/// Après connexion : liste des axes, sans retour possible vers l'écran de connexion.
void openHome(BuildContext context, AppServices services) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => AxesScreen(services: services)),
    (_) => false,
  );
}
